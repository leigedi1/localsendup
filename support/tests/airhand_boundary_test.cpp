// Exercise the local checks without running the companion or contacting a server.
#include "../../app/windows/runner/airhand_bridge.cpp"
#include <cstdio>

#define EXPECT(expr) do { if (!(expr)) { std::printf("Failed at line %d\n", __LINE__); return 1; } } while (0)

int main() {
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
