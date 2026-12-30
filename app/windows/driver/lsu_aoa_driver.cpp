// Minimal helper to check and install localsendup's WinUSB AOA INF using
// Microsoft's inbox winusb.sys (WHQL signed).
//
// Usage:
//   lsu_aoa_driver.exe --check    Exit 0 if localsendup_aoa.inf is in Driver Store, 1 otherwise.
//   lsu_aoa_driver.exe --install  Generate ephemeral self-signed catalog via PowerShell,
//                                 install INF via pnputil, rescan PnP devices, clean up root cert.

#define NOMINMAX
#include <windows.h>
#include <cwchar>
#include <string>

namespace {

std::wstring GetExeDir() {
  wchar_t buf[MAX_PATH] = {};
  DWORD n = ::GetModuleFileNameW(nullptr, buf, MAX_PATH);
  if (n == 0 || n >= MAX_PATH) return {};
  std::wstring path(buf, n);
  auto pos = path.find_last_of(L"\\/");
  return pos == std::wstring::npos ? std::wstring{} : path.substr(0, pos);
}

bool IsDriverInstalled() {
  wchar_t winDir[MAX_PATH] = {};
  if (!::GetWindowsDirectoryW(winDir, MAX_PATH)) return false;
  std::wstring pattern = std::wstring(winDir) + L"\\INF\\oem*.inf";
  WIN32_FIND_DATAW fd{};
  HANDLE find = ::FindFirstFileW(pattern.c_str(), &fd);
  if (find == INVALID_HANDLE_VALUE) return false;
  bool found = false;
  do {
    std::wstring path = std::wstring(winDir) + L"\\INF\\" + fd.cFileName;
    HANDLE f = ::CreateFileW(path.c_str(), GENERIC_READ, FILE_SHARE_READ, nullptr, OPEN_EXISTING, 0, nullptr);
    if (f == INVALID_HANDLE_VALUE) continue;
    DWORD size = ::GetFileSize(f, nullptr);
    if (size > 0 && size < 65536) {
      std::string text(size, '\0');
      DWORD read = 0;
      if (::ReadFile(f, text.data(), size, &read, nullptr) && read == size) {
        if (text.find("localsendup_aoa.cat") != std::string::npos ||
            text.find("localsendup USB Accessory (WinUSB)") != std::string::npos) {
          found = true;
        }
      }
    }
    ::CloseHandle(f);
    if (found) break;
  } while (::FindNextFileW(find, &fd));
  ::FindClose(find);
  return found;
}

std::wstring EscapeSingleQuotes(const std::wstring& s) {
  std::wstring out;
  out.reserve(s.size() + 8);
  for (wchar_t ch : s) {
    if (ch == L'\'') out.push_back(L'\'');
    out.push_back(ch);
  }
  return out;
}

std::wstring Base64EncodeUtf16Le(const std::wstring& text) {
  static constexpr wchar_t kTable[] =
      L"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
  const auto* bytes = reinterpret_cast<const unsigned char*>(text.data());
  const size_t len = text.size() * sizeof(wchar_t);
  std::wstring out;
  out.reserve(((len + 2) / 3) * 4);
  for (size_t i = 0; i < len; i += 3) {
    unsigned int v = bytes[i] << 16;
    if (i + 1 < len) v |= bytes[i + 1] << 8;
    if (i + 2 < len) v |= bytes[i + 2];
    out.push_back(kTable[(v >> 18) & 0x3f]);
    out.push_back(kTable[(v >> 12) & 0x3f]);
    out.push_back(i + 1 < len ? kTable[(v >> 6) & 0x3f] : L'=');
    out.push_back(i + 2 < len ? kTable[v & 0x3f] : L'=');
  }
  return out;
}

int InstallDriver() {
  std::wstring exeDir = GetExeDir();
  if (exeDir.empty()) return 2;
  std::wstring srcInf = exeDir + L"\\localsendup_aoa.inf";
  if (::GetFileAttributesW(srcInf.c_str()) == INVALID_FILE_ATTRIBUTES) return 3;

  std::wstring script =
      L"$ErrorActionPreference='Stop';"
      L"$tmp=Join-Path $env:TEMP ('lsu-aoa-'+[guid]::NewGuid().ToString('N').Substring(0,8));"
      L"New-Item -ItemType Directory -Path $tmp -Force|Out-Null;"
      L"$cert=$null;"
      L"try{"
      L"$inf=Join-Path $tmp 'localsendup_aoa.inf';"
      L"Copy-Item -LiteralPath '" + EscapeSingleQuotes(srcInf) + L"' -Destination $inf -Force;"
      L"$cert=New-SelfSignedCertificate -Type CodeSigningCert -Subject 'CN=localsendup AOA Driver' "
      L"-CertStoreLocation 'Cert:\\LocalMachine\\My' -KeyExportPolicy NonExportable;"
      L"$cat=Join-Path $tmp 'localsendup_aoa.cat';"
      L"New-FileCatalog -Path $tmp -CatalogFilePath $cat -CatalogVersion 2.0|Out-Null;"
      L"Set-AuthenticodeSignature -FilePath $cat -Certificate $cert -HashAlgorithm SHA256|Out-Null;"
      L"$cer=Join-Path $tmp 'localsendup_aoa.cer';"
      L"Export-Certificate -Cert $cert -FilePath $cer|Out-Null;"
      L"Import-Certificate -FilePath $cer -CertStoreLocation 'Cert:\\LocalMachine\\Root'|Out-Null;"
      L"Import-Certificate -FilePath $cer -CertStoreLocation 'Cert:\\LocalMachine\\TrustedPublisher'|Out-Null;"
      L"& pnputil.exe /add-driver $inf /install|Out-Null;"
      L"$rc=$LASTEXITCODE;"
      L"& pnputil.exe /scan-devices|Out-Null;"
      L"if($rc -ne 0 -and $rc -ne 259 -and $rc -ne 3010){exit $rc}"
      L"exit 0"
      L"}finally{"
      L"if($cert){"
      L"Remove-Item -LiteralPath ('Cert:\\LocalMachine\\Root\\'+$cert.Thumbprint) -Force -ErrorAction SilentlyContinue;"
      L"Remove-Item -LiteralPath ('Cert:\\LocalMachine\\My\\'+$cert.Thumbprint) -Force -ErrorAction SilentlyContinue;"
      L"}"
      L"Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue;"
      L"}";

  std::wstring cmd =
      L"powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -EncodedCommand " +
      Base64EncodeUtf16Le(script);
  STARTUPINFOW si{};
  si.cb = sizeof(si);
  si.dwFlags = STARTF_USESHOWWINDOW;
  si.wShowWindow = SW_HIDE;
  PROCESS_INFORMATION pi{};
  if (!::CreateProcessW(nullptr, cmd.data(), nullptr, nullptr, FALSE, CREATE_NO_WINDOW, nullptr, nullptr, &si, &pi)) {
    return static_cast<int>(::GetLastError());
  }
  ::WaitForSingleObject(pi.hProcess, 60000);
  DWORD exitCode = 1;
  ::GetExitCodeProcess(pi.hProcess, &exitCode);
  ::CloseHandle(pi.hThread);
  ::CloseHandle(pi.hProcess);
  return static_cast<int>(exitCode);
}

}  // namespace

int WINAPI wWinMain(HINSTANCE, HINSTANCE, PWSTR cmdLine, int) {
  if (cmdLine && wcsstr(cmdLine, L"--check")) {
    return IsDriverInstalled() ? 0 : 1;
  }
  if (cmdLine && wcsstr(cmdLine, L"--install")) {
    return InstallDriver();
  }
  return IsDriverInstalled() ? 0 : 1;
}
