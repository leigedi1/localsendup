// The companion owns the account and QUIC. No token or password crosses
// this pipe. Pin the running pipe server to the user's chosen installation.
#include <winsock2.h>
#include <windows.h>
#include <iphlpapi.h>
#include <tlhelp32.h>
#include <string>
#include <vector>
#include <algorithm>

namespace {
struct Owned {
  HANDLE h;
  ~Owned(){if(h && h!=INVALID_HANDLE_VALUE) CloseHandle(h);}
};
// Do not open executables on network shares. Reject device paths, alternate
// streams and paths redirected by junctions to another executable.
bool localExecutable(LPCWSTR path) {
  if (!path || !iswalpha(path[0]) || path[1] != L':' || path[2] != L'\\' ||
      wcschr(path + 2, L':') || wcschr(path, L'/')) return false;
  const auto base = wcsrchr(path, L'\\');
  if (!base || _wcsicmp(base + 1, L"airhand.exe")) return false;
  wchar_t root[] = {path[0], L':', L'\\', 0};
  if (GetDriveTypeW(root) != DRIVE_FIXED) return false;
  Owned file{CreateFileW(path, FILE_READ_ATTRIBUTES, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
                         nullptr, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr)};
  if (file.h == INVALID_HANDLE_VALUE) return false;
  std::vector<wchar_t> finalPath(32768);
  const DWORD length = GetFinalPathNameByHandleW(file.h, finalPath.data(), static_cast<DWORD>(finalPath.size()), 0);
  return length > 4 && length < finalPath.size() && !_wcsnicmp(finalPath.data(), L"\\\\?\\", 4) &&
         !_wcsicmp(finalPath.data() + 4, path);
}

bool sameUser(HANDLE process) {
  Owned self{nullptr}, other{nullptr};
  if (!OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &self.h) ||
      !OpenProcessToken(process, TOKEN_QUERY, &other.h)) return false;
  alignas(TOKEN_USER) BYTE a[sizeof(TOKEN_USER) + SECURITY_MAX_SID_SIZE]{};
  alignas(TOKEN_USER) BYTE b[sizeof(TOKEN_USER) + SECURITY_MAX_SID_SIZE]{};
  DWORD length = 0;
  return GetTokenInformation(self.h, TokenUser, a, sizeof(a), &length) &&
         GetTokenInformation(other.h, TokenUser, b, sizeof(b), &length) &&
         EqualSid(reinterpret_cast<TOKEN_USER*>(a)->User.Sid, reinterpret_cast<TOKEN_USER*>(b)->User.Sid);
}

bool trustedProcess(DWORD pid, LPCWSTR exe) {
  DWORD session = 0, other = 0;
  if (!ProcessIdToSessionId(GetCurrentProcessId(), &session) ||
      !ProcessIdToSessionId(pid, &other) || session != other || !localExecutable(exe)) return false;
  Owned process{OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, pid)};
  std::vector<wchar_t> path(32768);
  DWORD size = static_cast<DWORD>(path.size());
  return process.h && sameUser(process.h) && QueryFullProcessImageNameW(process.h, 0, path.data(), &size) &&
         !_wcsicmp(exe, path.data());
}

bool exchange(HANDLE pipe,bool reading,void* buf,DWORD size,ULONGLONG deadline) {
  Owned event{CreateEventW(nullptr,TRUE,FALSE,nullptr)};
  if(!event.h)return false;
  auto* p=static_cast<BYTE*>(buf);
  while(size){
    const auto now = GetTickCount64();
    if (now >= deadline) return false;
    ResetEvent(event.h);
    OVERLAPPED io{};
    io.hEvent=event.h;
    DWORD done=0;
    BOOL ok=reading?ReadFile(pipe,p,size,&done,&io):WriteFile(pipe,p,size,&done,&io);
    if(!ok){
      if(GetLastError()!=ERROR_IO_PENDING)return false;
      if(WaitForSingleObject(event.h,static_cast<DWORD>(deadline-now))!=WAIT_OBJECT_0){
        CancelIoEx(pipe,&io);
        GetOverlappedResult(pipe,&io,&done,TRUE);
        return false;
      }
      if(!GetOverlappedResult(pipe,&io,&done,FALSE))return false;
    }
    if(done==0 || done>size)return false;
    p+=done;
    size-=done;
  }
  return true;
}
}

extern "C" __declspec(dllexport) int LsuAirPath(wchar_t* out,int capacity){
  if(capacity<2)return 0;
  for(auto root:{HKEY_CURRENT_USER,HKEY_LOCAL_MACHINE}){
    for(DWORD view:{RRF_SUBKEY_WOW6464KEY,RRF_SUBKEY_WOW6432KEY}){
      std::vector<wchar_t> buf(32768);
      DWORD bytes=static_cast<DWORD>(buf.size()*sizeof(wchar_t));
      if(RegGetValueW(root,L"Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\Airhandup",
          L"InstallLocation",view|RRF_RT_REG_SZ,nullptr,buf.data(),&bytes)!=ERROR_SUCCESS)continue;
      std::wstring path(buf.data());
      path.erase(std::remove(path.begin(),path.end(),L'"'),path.end());
      if(path.empty())continue;
      if(path.back()!=L'\\')path+=L'\\';
      path+=L"airhand.exe";
      if(path.size()<static_cast<size_t>(capacity) && localExecutable(path.c_str())){
        wcscpy_s(out,static_cast<size_t>(capacity),path.c_str());
        return 1;
      }
    }
  }
  return 0;
}

// A live companion can be busy or still opening the pipe. Do not launch a
// second instance just because a status request timed out.
extern "C" __declspec(dllexport) int LsuAirRunning(LPCWSTR exe, DWORD pid) {
  if (pid) return trustedProcess(pid, exe) ? 1 : 0;
  Owned snapshot{CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0)};
  if (snapshot.h == INVALID_HANDLE_VALUE) return -1;
  PROCESSENTRY32W entry{};
  entry.dwSize = sizeof(entry);
  if (!Process32FirstW(snapshot.h, &entry)) return -1;
  do {
    if (!_wcsicmp(entry.szExeFile, L"airhand.exe") && trustedProcess(entry.th32ProcessID, exe)) return 1;
  } while (Process32NextW(snapshot.h, &entry));
  return 0;
}

// Negative values are local error categories. Do not forward system messages,
// process paths, account details or raw frames to the UI.
namespace {
constexpr int kUnavailable = -1, kDenied = -2, kUntrusted = -3, kTimeout = -4,
              kRejected = -5, kInvalidFrame = -6, kBusy = -7;

HANDLE openBridge(const std::wstring& name, ULONGLONG deadline, int* error) {
  for (;;) {
    HANDLE pipe = CreateFileW(name.c_str(), GENERIC_READ | GENERIC_WRITE, 0, nullptr, OPEN_EXISTING,
                              FILE_FLAG_OVERLAPPED | SECURITY_SQOS_PRESENT | SECURITY_IDENTIFICATION, nullptr);
    if (pipe != INVALID_HANDLE_VALUE) return pipe;
    const DWORD code = GetLastError();
    *error = code == ERROR_ACCESS_DENIED ? kDenied : code == ERROR_PIPE_BUSY ? kBusy : kUnavailable;
    const auto now = GetTickCount64();
    if (code != ERROR_PIPE_BUSY || now >= deadline) return INVALID_HANDLE_VALUE;
    // Older versions have one pipe instance. Wait for it to drain, but
    // never replay a request once writing has begun.
    if (!WaitNamedPipeW(name.c_str(), static_cast<DWORD>(deadline - now))) return INVALID_HANDLE_VALUE;
  }
}

int exchangeFrame(HANDLE pipe, char* request, DWORD length, char* reply, DWORD capacity, ULONGLONG deadline) {
  DWORD count = 0;
  auto failure = [deadline]() { return GetTickCount64() >= deadline ? kTimeout : kRejected; };
  if (!exchange(pipe, false, &length, sizeof(length), deadline) ||
      !exchange(pipe, false, request, length, deadline) ||
      !exchange(pipe, true, &count, sizeof(count), deadline)) return failure();
  if (!count || count > capacity) return kInvalidFrame;
  if (!exchange(pipe, true, reply, count, deadline)) return failure();
  return static_cast<int>(count);
}
}

extern "C" __declspec(dllexport) int LsuAirExchange(LPCWSTR exe, char* request, DWORD length,
                                                    char* reply, DWORD capacity, DWORD* serverPid) {
  *serverPid = 0;
  DWORD session = 0;
  if (!ProcessIdToSessionId(GetCurrentProcessId(), &session) || !length || length > 4096) return kInvalidFrame;
  const std::wstring name = L"\\\\.\\pipe\\Airhandup.LocalSendUp.1." + std::to_wstring(session);
  int error = kUnavailable;
  Owned pipe{openBridge(name, GetTickCount64() + 450, &error)};
  if (pipe.h == INVALID_HANDLE_VALUE) return error;
  ULONG pid = 0;
  if (!GetNamedPipeServerProcessId(pipe.h, &pid) || !trustedProcess(pid, exe)) return kUntrusted;
  const int result = exchangeFrame(pipe.h, request, length, reply, capacity, GetTickCount64() + 2600);
  if (result > 0) *serverPid = pid;
  return result;
}

extern "C" __declspec(dllexport) int LsuAirLocalPath(LPCWSTR exe) {
  return localExecutable(exe) ? 1 : 0;
}

// Only allow a listener owned by the process that answered our pipe request.
// A wildcard listener would also expose the tunnel to the LAN.
bool ownsLoopbackListener(DWORD pid, UINT32 port) {
  if (!pid || port < 1024 || port > 65535) return false;
  DWORD size = 0;
  if (GetExtendedTcpTable(nullptr, &size, FALSE, AF_INET, TCP_TABLE_OWNER_PID_LISTENER, 0) != ERROR_INSUFFICIENT_BUFFER)
    return false;
  for (int attempt = 0; attempt < 3 && size > 0 && size <= 16 * 1024 * 1024; ++attempt) {
    std::vector<BYTE> storage(size);
    auto table = reinterpret_cast<MIB_TCPTABLE_OWNER_PID*>(storage.data());
    DWORD result = GetExtendedTcpTable(table, &size, FALSE, AF_INET, TCP_TABLE_OWNER_PID_LISTENER, 0);
    if (result == ERROR_INSUFFICIENT_BUFFER) continue;
    if (result != NO_ERROR) return false;
    for (DWORD i = 0; i < table->dwNumEntries; ++i) {
      const auto& row = table->table[i];
      if (row.dwOwningPid == pid && row.dwLocalAddr == htonl(INADDR_LOOPBACK) &&
          ntohs(static_cast<u_short>(row.dwLocalPort)) == port) return true;
    }
    break;
  }
  return false;
}

extern "C" __declspec(dllexport) int LsuAirListener(LPCWSTR exe, DWORD pid, UINT32 port) {
  return trustedProcess(pid, exe) && ownsLoopbackListener(pid, port) ? 1 : 0;
}
