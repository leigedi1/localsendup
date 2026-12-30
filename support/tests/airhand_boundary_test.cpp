// Exercise the local checks without running the companion or contacting a server.
#include "../../app/windows/runner/airhand_bridge.cpp"
#include <cstdio>
#include <thread>

#define EXPECT(expr) do { if (!(expr)) { std::printf("Failed at line %d\n", __LINE__); return 1; } } while (0)

// A private fixture exercises the same overlapped pipe framing without using
// an account, connecting to the real application, or opening any network port.
int testExchange(bool tooLarge) {
  const std::wstring name = L"\\\\.\\pipe\\localsendup-test-" + std::to_wstring(GetCurrentProcessId());
  Owned server{CreateNamedPipeW(name.c_str(), PIPE_ACCESS_DUPLEX | FILE_FLAG_FIRST_PIPE_INSTANCE,
                               PIPE_TYPE_BYTE | PIPE_WAIT | PIPE_REJECT_REMOTE_CLIENTS, 1, 256, 256, 0, nullptr)};
  EXPECT(server.h != INVALID_HANDLE_VALUE);
  int error = 0;
  Owned client{openBridge(name, GetTickCount64() + 500, &error)};
  EXPECT(client.h != INVALID_HANDLE_VALUE);
  EXPECT(ConnectNamedPipe(server.h, nullptr) || GetLastError() == ERROR_PIPE_CONNECTED);
  EXPECT(openBridge(name, GetTickCount64() + 10, &error) == INVALID_HANDLE_VALUE && error == kBusy);
  char request[] = R"({"action":"status"})";
  char response[] = R"({"v":1,"account":0,"username":"","status":"login","peers":[]})";
  char buffer[128]{};
  bool ok = false;
  std::thread responder([&] {
    DWORD length = 0, n = 0;
    char wire[sizeof(request)]{};
    if (!ReadFile(server.h, &length, 4, &n, nullptr) || n != 4 || length != sizeof(request)-1 ||
        !ReadFile(server.h, wire, length, &n, nullptr) || n != length || strcmp(wire, request)) return;
    DWORD size = tooLarge ? 65537 : sizeof(response)-1;
    if (!WriteFile(server.h, &size, 4, &n, nullptr) || n != 4) return;
    ok = tooLarge || (WriteFile(server.h, response, 3, &n, nullptr) &&
                      WriteFile(server.h, response+3, size-3, &n, nullptr));
  });
  const int result = exchangeFrame(client.h, request, sizeof(request)-1, buffer, sizeof(buffer), GetTickCount64()+1500);
  CloseHandle(client.h);
  client.h = INVALID_HANDLE_VALUE;
  responder.join();
  EXPECT(ok);
  EXPECT(tooLarge ? result == kInvalidFrame : result == static_cast<int>(sizeof(response))-1 && !strcmp(response, buffer));
  return 0;
}

int main(int argc, char** argv) {
  if (argc == 2 && !strcmp(argv[1], "--check-install")) {
    wchar_t path[32768]{};
    const bool installed = LsuAirPath(path, 32768) == 1;
    std::printf("Installed: %d, running in current user session: %d\n",
                installed, installed ? LsuAirRunning(path, 0) : 0);
    return installed ? 0 : 1;
  }
  EXPECT(testExchange(false)==0);
  EXPECT(testExchange(true)==0);
  EXPECT(sameUser(GetCurrentProcess()));
  EXPECT(!localExecutable(L"airhand.exe"));
  EXPECT(!localExecutable(L"\\\\invalid\\share\\airhand.exe"));
  EXPECT(!localExecutable(L"C:\\file:stream\\airhand.exe"));
  EXPECT(!localExecutable(L"C:\\other.exe"));
  EXPECT(!trustedProcess(GetCurrentProcessId(), L"airhand.exe"));
  EXPECT(LsuAirRunning(L"airhand.exe", GetCurrentProcessId()) == 0);
  EXPECT(LsuAirRunning(L"airhand.exe", 0) == 0);
  WSADATA data{};
  EXPECT(WSAStartup(MAKEWORD(2, 2), &data) == 0);
  SOCKET listener = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
  EXPECT(listener != INVALID_SOCKET);
  sockaddr_in address{};
  address.sin_family = AF_INET;
  address.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
  EXPECT(bind(listener, reinterpret_cast<sockaddr*>(&address), sizeof(address)) == 0);
  EXPECT(listen(listener, 1) == 0);
  int len = sizeof(address);
  EXPECT(getsockname(listener, reinterpret_cast<sockaddr*>(&address), &len) == 0);
  const auto port = ntohs(address.sin_port);
  EXPECT(ownsLoopbackListener(GetCurrentProcessId(), port));
  EXPECT(!ownsLoopbackListener(GetCurrentProcessId() + 1, port));
  EXPECT(!ownsLoopbackListener(GetCurrentProcessId(), 0));
  EXPECT(!ownsLoopbackListener(GetCurrentProcessId(), 65536));
  closesocket(listener);
  EXPECT(!ownsLoopbackListener(GetCurrentProcessId(), port));
  WSACleanup();
  return 0;
}
