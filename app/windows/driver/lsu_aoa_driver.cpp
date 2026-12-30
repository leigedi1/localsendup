// Minimal elevated helper to install localsendup's WinUSB AOA INF using
// Microsoft's inbox winusb.sys (WHQL signed).
//
// Usage:
//   lsu_aoa_driver.exe --check    Exit 0 if localsendup_aoa.inf is in Driver Store, 1 otherwise.
//   lsu_aoa_driver.exe --install  Generate ephemeral self-signed catalog, install INF, rescan PnP.

#define NOMINMAX
#include <windows.h>
#include <cfgmgr32.h>
#include <newdev.h>
#include <setupapi.h>
#include <softpub.h>
#include <wincrypt.h>
#include <mscat.h>
#include <cwchar>
#include <string>
#include <vector>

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

bool CalcFileSha1(const std::wstring& path, std::vector<BYTE>& hash) {
  HANDLE file = ::CreateFileW(path.c_str(), GENERIC_READ, FILE_SHARE_READ, nullptr, OPEN_EXISTING, 0, nullptr);
  if (file == INVALID_HANDLE_VALUE) return false;
  HCRYPTPROV prov = 0;
  HCRYPTHASH hHash = 0;
  bool ok = false;
  if (::CryptAcquireContextW(&prov, nullptr, nullptr, PROV_RSA_FULL, CRYPT_VERIFYCONTEXT) &&
      ::CryptCreateHash(prov, CALG_SHA1, 0, 0, &hHash)) {
    BYTE buf[8192];
    DWORD read = 0;
    ok = true;
    while (::ReadFile(file, buf, sizeof(buf), &read, nullptr) && read > 0) {
      if (!::CryptHashData(hHash, buf, read, 0)) {
        ok = false;
        break;
      }
    }
    if (ok) {
      DWORD len = 20;
      hash.resize(len);
      ok = ::CryptGetHashParam(hHash, HP_HASHVAL, hash.data(), &len, 0) != FALSE;
      if (ok) hash.resize(len);
    }
  }
  if (hHash) ::CryptDestroyHash(hHash);
  if (prov) ::CryptReleaseContext(prov, 0);
  ::CloseHandle(file);
  return ok;
}

bool BuildCatalog(const std::wstring& infPath, const std::wstring& catPath) {
  std::vector<BYTE> sha1;
  if (!CalcFileSha1(infPath, sha1)) return false;

  HANDLE hCat = ::CryptCATOpen(const_cast<LPWSTR>(catPath.c_str()), CRYPTCAT_OPEN_CREATENEW, 0, 0, 0);
  if (hCat == INVALID_HANDLE_VALUE) return false;

  bool ok = false;
  CRYPTCATATTRIBUTE* osAttr = ::CryptCATPutCatAttrInfo(
      hCat, const_cast<LPWSTR>(L"OS"), CRYPTCAT_ATTR_AUTHENTICATED | CRYPTCAT_ATTR_NAMEASCII | CRYPTCAT_ATTR_DATAASCII,
      static_cast<DWORD>((wcslen(L"2:10.0") + 1) * sizeof(wchar_t)),
      reinterpret_cast<BYTE*>(const_cast<LPWSTR>(L"2:10.0")));
  if (osAttr) {
    // Member reference tag is lowercase hex SHA-1 of the INF.
    std::wstring tag;
    const wchar_t* hex = L"0123456789ABCDEF";
    for (BYTE b : sha1) {
      tag.push_back(hex[(b >> 4) & 0xF]);
      tag.push_back(hex[b & 0xF]);
    }
    // Use standard indirect data GUID for catalog member.
    GUID actionGuid = {0xDE351A42, 0x8E59, 0x11D0, {0x8C, 0x47, 0x00, 0xC0, 0x4F, 0xC2, 0x95, 0xEE}};
    CRYPTCATMEMBER* member = ::CryptCATPutMemberInfo(
        hCat, const_cast<LPWSTR>(infPath.c_str()), const_cast<LPWSTR>(tag.c_str()),
        &actionGuid, 0, static_cast<DWORD>(sha1.size()), sha1.data());
    if (member) {
      ::CryptCATPutAttrInfo(
          hCat, member, const_cast<LPWSTR>(L"File"),
          CRYPTCAT_ATTR_AUTHENTICATED | CRYPTCAT_ATTR_NAMEASCII | CRYPTCAT_ATTR_DATAASCII,
          static_cast<DWORD>((wcslen(L"localsendup_aoa.inf") + 1) * sizeof(wchar_t)),
          reinterpret_cast<BYTE*>(const_cast<LPWSTR>(L"localsendup_aoa.inf")));
      ok = ::CryptCATPersistStore(hCat) != FALSE;
    }
  }
  ::CryptCATClose(hCat);
  return ok;
}

using SignerSignExFn = HRESULT(WINAPI*)(
    DWORD, void*, void*, void*, LPCWSTR, void*, void*, void*, void**);

struct SignerFileInfo {
  DWORD cbSize;
  LPCWSTR pwszFileName;
  HANDLE hFile;
};
struct SignerSubjectInfo {
  DWORD cbSize;
  DWORD* pdwIndex;
  DWORD dwSubjectChoice;
  SignerFileInfo* pSignerFileInfo;
};
struct SignerCertStoreInfo {
  DWORD cbSize;
  PCCERT_CONTEXT pSigningCert;
  DWORD dwCertPolicy;
  HCERTSTORE hCertStore;
};
struct SignerCert {
  DWORD cbSize;
  DWORD dwCertChoice;
  SignerCertStoreInfo* pCertStoreInfo;
  HWND hwnd;
};
struct SignerSignatureInfo {
  DWORD cbSize;
  ALG_ID algidHash;
  DWORD dwAttrChoice;
  void* pAttrAuthcode;
  PCRYPT_ATTRIBUTES psAuthenticated;
  PCRYPT_ATTRIBUTES psUnauthenticated;
};

bool SignCatalog(const std::wstring& catPath, PCCERT_CONTEXT cert) {
  HMODULE mod = ::LoadLibraryW(L"mssign32.dll");
  if (!mod) return false;
  auto signEx = reinterpret_cast<SignerSignExFn>(::GetProcAddress(mod, "SignerSignEx"));
  bool ok = false;
  if (signEx) {
    DWORD idx = 0;
    SignerFileInfo fileInfo{sizeof(SignerFileInfo), catPath.c_str(), nullptr};
    SignerSubjectInfo subj{sizeof(SignerSubjectInfo), &idx, 1 /*SIGNER_SUBJECT_FILE*/, &fileInfo};
    SignerCertStoreInfo storeInfo{sizeof(SignerCertStoreInfo), cert, 2 /*SIGNER_CERT_POLICY_CHAIN*/, nullptr};
    SignerCert sCert{sizeof(SignerCert), 2 /*SIGNER_CERT_STORE*/, &storeInfo, nullptr};
    SignerSignatureInfo sigInfo{sizeof(SignerSignatureInfo), CALG_SHA_256, 0, nullptr, nullptr, nullptr};
    HRESULT hr = signEx(0, &subj, &sCert, &sigInfo, nullptr, nullptr, nullptr, nullptr, nullptr);
    ok = SUCCEEDED(hr);
  }
  ::FreeLibrary(mod);
  return ok;
}

void AddCertToStore(LPCWSTR storeName, PCCERT_CONTEXT cert) {
  HCERTSTORE store = ::CertOpenStore(
      CERT_STORE_PROV_SYSTEM_W, 0, 0,
      CERT_SYSTEM_STORE_LOCAL_MACHINE | CERT_STORE_OPEN_EXISTING_FLAG, storeName);
  if (!store) return;
  ::CertAddCertificateContextToStore(store, cert, CERT_STORE_ADD_REPLACE_EXISTING, nullptr);
  ::CertCloseStore(store, 0);
}

void RemoveCertFromStore(LPCWSTR storeName, PCCERT_CONTEXT cert) {
  HCERTSTORE store = ::CertOpenStore(
      CERT_STORE_PROV_SYSTEM_W, 0, 0,
      CERT_SYSTEM_STORE_LOCAL_MACHINE | CERT_STORE_OPEN_EXISTING_FLAG, storeName);
  if (!store) return;
  PCCERT_CONTEXT found = ::CertFindCertificateInStore(
      store, X509_ASN_ENCODING | PKCS_7_ASN_ENCODING, 0, CERT_FIND_EXISTING, cert, nullptr);
  if (found) ::CertDeleteCertificateFromStore(found);
  ::CertCloseStore(store, 0);
}

int InstallDriver() {
  std::wstring exeDir = GetExeDir();
  if (exeDir.empty()) return 2;
  std::wstring srcInf = exeDir + L"\\localsendup_aoa.inf";
  if (::GetFileAttributesW(srcInf.c_str()) == INVALID_FILE_ATTRIBUTES) return 3;

  wchar_t tempBase[MAX_PATH] = {};
  if (!::GetTempPathW(MAX_PATH, tempBase)) return 4;
  std::wstring tempDir = std::wstring(tempBase) + L"lsu-aoa-drv-" + std::to_wstring(::GetTickCount64());
  ::CreateDirectoryW(tempDir.c_str(), nullptr);
  std::wstring infPath = tempDir + L"\\localsendup_aoa.inf";
  std::wstring catPath = tempDir + L"\\localsendup_aoa.cat";
  if (!::CopyFileW(srcInf.c_str(), infPath.c_str(), FALSE)) return 5;

  // Generate ephemeral self-signed code-signing certificate.
  const wchar_t* container = L"localsendup_aoa_ephemeral_key";
  HCRYPTPROV prov = 0;
  ::CryptAcquireContextW(&prov, container, MS_ENHANCED_PROV_W, PROV_RSA_FULL, CRYPT_DELETEKEYSET);
  if (!::CryptAcquireContextW(&prov, container, MS_ENHANCED_PROV_W, PROV_RSA_FULL, CRYPT_NEWKEYSET)) return 6;
  HCRYPTKEY key = 0;
  if (!::CryptGenKey(prov, AT_SIGNATURE, (2048 << 16) | CRYPT_EXPORTABLE, &key)) {
    ::CryptReleaseContext(prov, 0);
    return 7;
  }
  ::CryptDestroyKey(key);

  CERT_NAME_BLOB subject{};
  const wchar_t* x500 = L"CN=localsendup AOA Driver";
  DWORD cbName = 0;
  ::CertStrToNameW(X509_ASN_ENCODING, x500, CERT_X500_NAME_STR, nullptr, nullptr, &cbName, nullptr);
  std::vector<BYTE> nameBuf(cbName);
  subject.pbData = nameBuf.data();
  subject.cbData = cbName;
  ::CertStrToNameW(X509_ASN_ENCODING, x500, CERT_X500_NAME_STR, nullptr, nameBuf.data(), &cbName, nullptr);

  CRYPT_KEY_PROV_INFO kpi{};
  kpi.pwszContainerName = const_cast<LPWSTR>(container);
  kpi.pwszProvName = const_cast<LPWSTR>(MS_ENHANCED_PROV_W);
  kpi.dwProvType = PROV_RSA_FULL;
  kpi.dwKeySpec = AT_SIGNATURE;

  CRYPT_ALGORITHM_IDENTIFIER sigAlg{};
  sigAlg.pszObjId = const_cast<LPSTR>(szOID_RSA_SHA256RSA);

  PCCERT_CONTEXT cert = ::CertCreateSelfSignCertificate(prov, &subject, 0, &kpi, &sigAlg, nullptr, nullptr, nullptr);
  if (!cert) {
    ::CryptReleaseContext(prov, 0);
    return 8;
  }

  int exitCode = 0;
  if (!BuildCatalog(infPath, catPath)) {
    exitCode = 9;
  } else if (!SignCatalog(catPath, cert)) {
    exitCode = 10;
  } else {
    AddCertToStore(L"Root", cert);
    AddCertToStore(L"TrustedPublisher", cert);

    BOOL reboot = FALSE;
    if (!::DiInstallDriverW(nullptr, infPath.c_str(), DIIRFLAG_FORCE_INF, &reboot)) {
      exitCode = static_cast<int>(::GetLastError());
      if (exitCode == 0) exitCode = 11;
    } else {
      DEVINST rootDev = 0;
      if (::CM_Locate_DevNodeW(&rootDev, nullptr, CM_LOCATE_DEVNODE_NORMAL) == CR_SUCCESS) {
        ::CM_Reenumerate_DevNode(rootDev, 0);
      }
    }

    // Never leave an ephemeral root certificate installed.
    RemoveCertFromStore(L"Root", cert);
  }

  ::CertFreeCertificateContext(cert);
  ::CryptReleaseContext(prov, 0);
  ::CryptAcquireContextW(&prov, container, MS_ENHANCED_PROV_W, PROV_RSA_FULL, CRYPT_DELETEKEYSET);

  ::DeleteFileW(catPath.c_str());
  ::DeleteFileW(infPath.c_str());
  ::RemoveDirectoryW(tempDir.c_str());
  return exitCode;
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
