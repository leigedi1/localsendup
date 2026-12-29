// The companion owns the account and QUIC. No token or password crosses
// this pipe. Pin the running pipe server to the user's chosen installation.
#include <windows.h>
#include <string>
#include <vector>
#include <algorithm>

namespace {
struct Owned {
  HANDLE h;
  ~Owned(){if(h && h!=INVALID_HANDLE_VALUE) CloseHandle(h);}
};
bool exchange(HANDLE pipe,bool reading,void* buf,DWORD size) {
  Owned event{CreateEventW(nullptr,TRUE,FALSE,nullptr)};
  if(!event.h)return false;
  auto* p=static_cast<BYTE*>(buf);
  while(size){
    ResetEvent(event.h);
    OVERLAPPED io{};
    io.hEvent=event.h;
    DWORD done=0;
    BOOL ok=reading?ReadFile(pipe,p,size,&done,&io):WriteFile(pipe,p,size,&done,&io);
    if(!ok){
      if(GetLastError()!=ERROR_IO_PENDING)return false;
      if(WaitForSingleObject(event.h,1800)!=WAIT_OBJECT_0){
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
      if(path.size()<static_cast<size_t>(capacity) && GetFileAttributesW(path.c_str())!=INVALID_FILE_ATTRIBUTES){
        wcscpy_s(out,static_cast<size_t>(capacity),path.c_str());
        return 1;
      }
    }
  }
  return 0;
}

extern "C" __declspec(dllexport) int LsuAirExchange(LPCWSTR exe,char* request,DWORD length,char* reply,DWORD capacity){
  DWORD session=0;
  if(!ProcessIdToSessionId(GetCurrentProcessId(),&session) || !length || length>4096)return 0;
  const std::wstring name=L"\\\\.\\pipe\\Airhandup.LocalSendUp.1."+std::to_wstring(session);
  Owned pipe{CreateFileW(name.c_str(),GENERIC_READ|GENERIC_WRITE,0,nullptr,OPEN_EXISTING,
                        FILE_FLAG_OVERLAPPED|SECURITY_SQOS_PRESENT|SECURITY_IDENTIFICATION,nullptr)};
  if(pipe.h==INVALID_HANDLE_VALUE)return 0;
  ULONG pid=0;
  if(!GetNamedPipeServerProcessId(pipe.h,&pid))return 0;
  Owned process{OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION,FALSE,pid)};
  std::vector<wchar_t> path(32768);
  DWORD size=static_cast<DWORD>(path.size());
  if(!process.h || !QueryFullProcessImageNameW(process.h,0,path.data(),&size) || _wcsicmp(exe,path.data()))return 0;
  DWORD count=0;
  if(!exchange(pipe.h,false,&length,sizeof(length)) || !exchange(pipe.h,false,request,length) ||
     !exchange(pipe.h,true,&count,sizeof(count)) || !count || count>capacity || !exchange(pipe.h,true,reply,count))return 0;
  return static_cast<int>(count);
}
