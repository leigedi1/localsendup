// Minimal helper to check and install localsendup's WinUSB AOA INF using
// Microsoft's inbox winusb.sys (WHQL signed) and pre-built PnP catalog.
//
// Usage:
//   lsu_aoa_driver.exe --check    Exit 0 if localsendup_aoa.inf is in Driver Store, 1 otherwise.
//   lsu_aoa_driver.exe --install  Sign pre-built PnP catalog with local cert, trust public cert,
//                                 install INF via pnputil, rescan PnP devices.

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

std::string ReadExpectedDriverVersion() {
  std::wstring exeDir = GetExeDir();
  if (!exeDir.empty()) {
    std::wstring infPath = exeDir + L"\\localsendup_aoa.inf";
    HANDLE f = ::CreateFileW(infPath.c_str(), GENERIC_READ, FILE_SHARE_READ, nullptr, OPEN_EXISTING, 0, nullptr);
    if (f != INVALID_HANDLE_VALUE) {
      DWORD size = ::GetFileSize(f, nullptr);
      if (size > 0 && size < 65536) {
        std::string text(size, '\0');
        DWORD read = 0;
        if (::ReadFile(f, text.data(), size, &read, nullptr) && read == size) {
          auto pos = text.find("DriverVer");
          if (pos != std::string::npos) {
            auto comma = text.find(',', pos);
            auto eol = text.find_first_of("\r\n", pos);
            if (comma != std::string::npos && (eol == std::string::npos || comma < eol)) {
              std::string ver = text.substr(comma + 1, eol == std::string::npos ? std::string::npos : eol - comma - 1);
              while (!ver.empty() && (ver.front() == ' ' || ver.front() == '\t')) ver.erase(ver.begin());
              while (!ver.empty() && (ver.back() == ' ' || ver.back() == '\t')) ver.pop_back();
              if (!ver.empty()) {
                ::CloseHandle(f);
                return ver;
              }
            }
          }
        }
      }
      ::CloseHandle(f);
    }
  }
  return "1.0.1.10001";
}

bool IsDriverInstalled() {
  const std::string expectedVer = ReadExpectedDriverVersion();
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
        bool matchesName = text.find("localsendup_aoa.cat") != std::string::npos ||
                           text.find("localsendup USB Accessory (WinUSB)") != std::string::npos;
        bool matchesVer = text.find(expectedVer) != std::string::npos;
        bool matchesHw = text.find("WINUSB.NT.HW") != std::string::npos;
        if (matchesName && matchesVer && matchesHw) {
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
  std::wstring srcCat = exeDir + L"\\localsendup_aoa.cat";
  if (::GetFileAttributesW(srcInf.c_str()) == INVALID_FILE_ATTRIBUTES ||
      ::GetFileAttributesW(srcCat.c_str()) == INVALID_FILE_ATTRIBUTES) {
    return 3;
  }

  wchar_t tempBase[MAX_PATH] = {};
  DWORD n = ::GetTempPathW(MAX_PATH, tempBase);
  if (n == 0 || n >= MAX_PATH) return 2;
  std::wstring workDir = std::wstring(tempBase) + L"lsu-aoa-" + std::to_wstring(::GetTickCount64());
  if (!::CreateDirectoryW(workDir.c_str(), nullptr) && ::GetLastError() != ERROR_ALREADY_EXISTS) {
    return 2;
  }

  std::wstring dstInf = workDir + L"\\localsendup_aoa.inf";
  std::wstring dstCat = workDir + L"\\localsendup_aoa.cat";
  if (!::CopyFileW(srcInf.c_str(), dstInf.c_str(), FALSE) ||
      !::CopyFileW(srcCat.c_str(), dstCat.c_str(), FALSE)) {
    ::DeleteFileW(dstInf.c_str());
    ::DeleteFileW(dstCat.c_str());
    ::RemoveDirectoryW(workDir.c_str());
    return 3;
  }

  std::wstring psWork = EscapeSingleQuotes(workDir);
  std::wstring psInf = EscapeSingleQuotes(dstInf);
  std::wstring psCat = EscapeSingleQuotes(dstCat);

  std::wstring script =
      L"$ErrorActionPreference='Stop';"
      L"$log=Join-Path ([Environment]::GetFolderPath('CommonApplicationData')) 'localsendup_aoa_driver.log';"
      L"function Log($m){Add-Content -LiteralPath $log -Value ((Get-Date -Format 's')+' '+$m) -Encoding utf8};"
      L"$tmp='" + psWork + L"';"
      L"$inf='" + psInf + L"';"
      L"$cat='" + psCat + L"';"
      L"$cert=$null;"
      L"try{"
      L"Log 'Start installing localsendup AOA driver';"
      L"$cert=New-SelfSignedCertificate -Type CodeSigningCert -Subject 'CN=localsendup AOA Driver' "
      L"-CertStoreLocation 'Cert:\\LocalMachine\\My' -KeyExportPolicy NonExportable -NotAfter (Get-Date).AddYears(10);"
      L"$cer=Join-Path $tmp 'localsendup_aoa.cer';"
      L"Export-Certificate -Cert $cert -FilePath $cer|Out-Null;"
      L"Import-Certificate -FilePath $cer -CertStoreLocation 'Cert:\\LocalMachine\\Root'|Out-Null;"
      L"Import-Certificate -FilePath $cer -CertStoreLocation 'Cert:\\LocalMachine\\TrustedPublisher'|Out-Null;"
      L"$sig=Set-AuthenticodeSignature -FilePath $cat -Certificate $cert -HashAlgorithm SHA256;"
      L"Log ('Catalog signature status: '+$sig.Status);"
      L"if($sig.Status -ne 'Valid'){throw ('Catalog signature invalid: '+$sig.StatusMessage)};"
      L"$out=& pnputil.exe /add-driver $inf /install 2>&1;"
      L"$prc=$LASTEXITCODE;"
      L"Log ('pnputil /add-driver exit='+$prc+' output='+($out -join ' | '));"
      L"& pnputil.exe /scan-devices 2>&1|Out-Null;"
      L"if($prc -ne 0 -and $prc -ne 259 -and $prc -ne 3010){exit $prc};"
      L"exit 0"
      L"}catch{"
      L"Log ('ERROR: '+$_.Exception.Message);"
      L"exit 1"
      L"}finally{"
      L"if($cert){"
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
