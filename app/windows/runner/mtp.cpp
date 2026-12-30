// Windows Portable Devices. Every operation runs on a worker isolate, with
// all COM objects opened and released on that call's thread.
#include <windows.h>
#include <PortableDeviceApi.h>
#include <PortableDevice.h>
#include <wrl/client.h>
#include <algorithm>
#include <string>
#include <vector>
#include <functional>

DWORD LsuPortableSpeed(LPCWSTR path);

using Microsoft::WRL::ComPtr;
namespace {
#define CHECK(call) do { const HRESULT hr_ = (call); if (FAILED(hr_)) return hr_; } while (0)
using Row = void (*)(const wchar_t*,const wchar_t*,int,UINT64);
using Progress = std::function<void(UINT64,UINT64)>;
struct Apartment {
  HRESULT result = CoInitializeEx(nullptr, COINIT_MULTITHREADED);
  ~Apartment() { if (SUCCEEDED(result)) CoUninitialize(); }
};
struct Text {
  PWSTR value = nullptr;
  ~Text() { CoTaskMemFree(value); }
};
struct Ids {
  std::vector<PWSTR> ids;
  explicit Ids(DWORD count) : ids(count) {}
  ~Ids() { for(auto id : ids) CoTaskMemFree(id); }
};
struct Device {
  ComPtr<IPortableDevice> device;
  ComPtr<IPortableDeviceContent> content;
  ComPtr<IPortableDeviceProperties> props;
  HRESULT open(LPCWSTR id, bool writing) {
    ComPtr<IPortableDeviceValues> client;
    CHECK(CoCreateInstance(CLSID_PortableDeviceValues,nullptr,CLSCTX_INPROC_SERVER,IID_PPV_ARGS(&client)));
    CHECK(client->SetStringValue(WPD_CLIENT_NAME,L"localsendup"));
    CHECK(client->SetUnsignedIntegerValue(WPD_CLIENT_DESIRED_ACCESS,writing ? GENERIC_READ | GENERIC_WRITE : GENERIC_READ));
    CHECK(CoCreateInstance(CLSID_PortableDeviceFTM,nullptr,CLSCTX_INPROC_SERVER,IID_PPV_ARGS(&device)));
    CHECK(device->Open(id,client.Get()));
    CHECK(device->Content(&content));
    return content->Properties(&props);
  }

  HRESULT createFolder(LPCWSTR parent, LPCWSTR name) {
    ComPtr<IPortableDeviceValues> values;
    CHECK(CoCreateInstance(CLSID_PortableDeviceValues, nullptr, CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&values)));
    CHECK(values->SetStringValue(WPD_OBJECT_PARENT_ID, parent));
    CHECK(values->SetStringValue(WPD_OBJECT_NAME, name));
    CHECK(values->SetStringValue(WPD_OBJECT_ORIGINAL_FILE_NAME, name));
    CHECK(values->SetGuidValue(WPD_OBJECT_CONTENT_TYPE, WPD_CONTENT_TYPE_FOLDER));
    CHECK(values->SetGuidValue(WPD_OBJECT_FORMAT, WPD_OBJECT_FORMAT_PROPERTIES_ONLY));
    Text created;
    return content->CreateObjectWithPropertiesOnly(values.Get(), &created.value);
  }

  HRESULT deleteEmptyFolder(LPCWSTR parent, LPCWSTR name, LPCWSTR id) {
    // Object IDs may be reused after reconnecting. Verify the target again on
    // the open device before deleting, and never request recursive deletion.
    ComPtr<IPortableDeviceKeyCollection> keys;
    CHECK(CoCreateInstance(CLSID_PortableDeviceKeyCollection, nullptr, CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&keys)));
    for (auto key : {WPD_OBJECT_PARENT_ID, WPD_OBJECT_NAME, WPD_OBJECT_ORIGINAL_FILE_NAME, WPD_OBJECT_CONTENT_TYPE})
      CHECK(keys->Add(key));
    ComPtr<IPortableDeviceValues> data;
    CHECK(props->GetValues(id, keys.Get(), &data));
    GUID type{};
    Text actualParent, actualName;
    CHECK(data->GetGuidValue(WPD_OBJECT_CONTENT_TYPE, &type));
    CHECK(data->GetStringValue(WPD_OBJECT_PARENT_ID, &actualParent.value));
    if (FAILED(data->GetStringValue(WPD_OBJECT_ORIGINAL_FILE_NAME, &actualName.value)))
      CHECK(data->GetStringValue(WPD_OBJECT_NAME, &actualName.value));
    if (type != WPD_CONTENT_TYPE_FOLDER || !actualParent.value || !actualName.value ||
        wcscmp(parent, actualParent.value) || wcscmp(name, actualName.value)) return E_ACCESSDENIED;
    ComPtr<IEnumPortableDeviceObjectIDs> children;
    CHECK(content->EnumObjects(0, id, nullptr, &children));
    Text child;
    DWORD count = 0;
    CHECK(children->Next(1, &child.value, &count));
    if (count) return HRESULT_FROM_WIN32(ERROR_DIR_NOT_EMPTY);
    children.Reset();
    ComPtr<IPortableDevicePropVariantCollection> targets;
    CHECK(CoCreateInstance(CLSID_PortableDevicePropVariantCollection, nullptr, CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&targets)));
    PROPVARIANT value{};
    value.vt = VT_LPWSTR;
    value.pwszVal = const_cast<PWSTR>(id);
    CHECK(targets->Add(&value));
    const HRESULT result = content->Delete(PORTABLE_DEVICE_DELETE_NO_RECURSION, targets.Get(), nullptr);
    return result == S_FALSE ? E_FAIL : result;
  }

  HRESULT list(LPCWSTR parent,Row row) {
    ComPtr<IEnumPortableDeviceObjectIDs> cursor;
    CHECK(content->EnumObjects(0,parent,nullptr,&cursor));
    ComPtr<IPortableDeviceKeyCollection> keys;
    CHECK(CoCreateInstance(CLSID_PortableDeviceKeyCollection,nullptr,CLSCTX_INPROC_SERVER,IID_PPV_ARGS(&keys)));
    for(auto key : {WPD_OBJECT_NAME,WPD_OBJECT_ORIGINAL_FILE_NAME,WPD_OBJECT_CONTENT_TYPE,
                     WPD_OBJECT_SIZE,WPD_FUNCTIONAL_OBJECT_CATEGORY}) CHECK(keys->Add(key));
    for (;;) {
      Ids batch(32);
      DWORD count = 0;
      CHECK(cursor->Next(32,batch.ids.data(),&count));
      if(!count) return S_OK;
      for(DWORD i=0;i<count;i++) {
        auto id=batch.ids[i];
        ComPtr<IPortableDeviceValues> data;
        CHECK(props->GetValues(id,keys.Get(),&data));
        GUID type{},category{};
        CHECK(data->GetGuidValue(WPD_OBJECT_CONTENT_TYPE,&type));
        int kind = type==WPD_CONTENT_TYPE_FOLDER ? 1 : 0;
        if(type==WPD_CONTENT_TYPE_FUNCTIONAL_OBJECT) {
          if(FAILED(data->GetGuidValue(WPD_FUNCTIONAL_OBJECT_CATEGORY,&category)) || category!=WPD_FUNCTIONAL_CATEGORY_STORAGE) continue;
          kind=2;
        }
        Text name;
        if(FAILED(data->GetStringValue(WPD_OBJECT_ORIGINAL_FILE_NAME,&name.value)))
          CHECK(data->GetStringValue(WPD_OBJECT_NAME,&name.value));
        ULONGLONG size=0;
        data->GetUnsignedLargeIntegerValue(WPD_OBJECT_SIZE,&size);
        if(name.value && *name.value) row(id,name.value,kind,size);
      }
    }
  }
};
HRESULT enumerate(Row row) {
  ComPtr<IPortableDeviceManager> mgr;
  CHECK(CoCreateInstance(CLSID_PortableDeviceManager,nullptr,CLSCTX_INPROC_SERVER,IID_PPV_ARGS(&mgr)));
  DWORD count=0;
  CHECK(mgr->GetDevices(nullptr,&count));
  if(!count) return S_OK;
  Ids devices(count);
  CHECK(mgr->GetDevices(devices.ids.data(),&count));
  for(DWORD i=0;i<count;i++) {
    auto id=devices.ids[i];
    if(!id || _wcsnicmp(id,L"\\\\?\\usb#",8)!=0) continue;
    DWORD n=0;
    mgr->GetDeviceFriendlyName(id,nullptr,&n);
    std::vector<wchar_t> label(n+1);
    if(n) mgr->GetDeviceFriendlyName(id,label.data(),&n);
    row(id,label[0] ? label.data() : L"USB (MTP)",3,LsuPortableSpeed(id));
  }
  return S_OK;
}

struct LocalFile {
  HANDLE file=INVALID_HANDLE_VALUE;
  void close() {
    if(file!=INVALID_HANDLE_VALUE){ CloseHandle(file); file=INVALID_HANDLE_VALUE; }
  }
  ~LocalFile(){ close(); }
};
HRESULT pump(IStream* stream,HANDLE file,bool upload,DWORD optimal,UINT64 expected,volatile LONG* stop,Progress progress) {
  std::vector<BYTE> buf(std::clamp<DWORD>(optimal ? optimal : 262144, 32768, 1048576));
  UINT64 done=0;
  ULONGLONG tick=GetTickCount64();
  while(true) {
    if(InterlockedCompareExchange(stop,0,0)) return HRESULT_FROM_WIN32(ERROR_CANCELLED);
    DWORD got=0;
    if(upload) {
      if(!ReadFile(file,buf.data(),static_cast<DWORD>(buf.size()),&got,nullptr)) return HRESULT_FROM_WIN32(GetLastError());
    } else {
      CHECK(stream->Read(buf.data(),static_cast<ULONG>(buf.size()),&got));
    }
    if(!got) break;
    if(expected && got>expected-done) return HRESULT_FROM_WIN32(ERROR_INVALID_DATA);
    for(DWORD at=0;at<got;) {
      DWORD written=0;
      if(upload) {
        CHECK(stream->Write(buf.data()+at,got-at,&written));
      } else if(!WriteFile(file,buf.data()+at,got-at,&written,nullptr)) return HRESULT_FROM_WIN32(GetLastError());
      if(!written || written>got-at) return STG_E_WRITEFAULT;
      at+=written;
    }
    done+=got;
    if(GetTickCount64()-tick>=120) { progress(done,expected); tick=GetTickCount64(); }
  }
  if(InterlockedCompareExchange(stop,0,0)) return HRESULT_FROM_WIN32(ERROR_CANCELLED);
  if((expected || upload) && done!=expected) return HRESULT_FROM_WIN32(ERROR_HANDLE_EOF);
  progress(done,expected);
  return S_OK;
}
HRESULT transfer(Device& dev,LPCWSTR object,LPCWSTR path,LPCWSTR name,bool upload,UINT64 expected,volatile LONG* stop,Progress progress) {
  LocalFile local;
  ComPtr<IStream> stream;
  DWORD optimal=0;
  if(upload){
    if(!*name || wcspbrk(name,L"\\/:") || !wcscmp(name,L".") || !wcscmp(name,L"..")) return E_INVALIDARG;
    local.file=CreateFileW(path,GENERIC_READ,FILE_SHARE_READ,nullptr,OPEN_EXISTING,FILE_FLAG_SEQUENTIAL_SCAN,nullptr);
    if(local.file==INVALID_HANDLE_VALUE) return HRESULT_FROM_WIN32(GetLastError());
    LARGE_INTEGER size{};
    if(!GetFileSizeEx(local.file,&size)) return HRESULT_FROM_WIN32(GetLastError());
    expected=static_cast<UINT64>(size.QuadPart);
    ComPtr<IPortableDeviceValues> values;
    CHECK(CoCreateInstance(CLSID_PortableDeviceValues,nullptr,CLSCTX_INPROC_SERVER,IID_PPV_ARGS(&values)));
    CHECK(values->SetStringValue(WPD_OBJECT_PARENT_ID,object));
    CHECK(values->SetStringValue(WPD_OBJECT_NAME,name));
    CHECK(values->SetStringValue(WPD_OBJECT_ORIGINAL_FILE_NAME,name));
    CHECK(values->SetUnsignedLargeIntegerValue(WPD_OBJECT_SIZE,expected));
    CHECK(values->SetGuidValue(WPD_OBJECT_CONTENT_TYPE,WPD_CONTENT_TYPE_GENERIC_FILE));
    CHECK(values->SetGuidValue(WPD_OBJECT_FORMAT,WPD_OBJECT_FORMAT_UNSPECIFIED));
    CHECK(dev.content->CreateObjectWithPropertiesAndData(values.Get(),&stream,&optimal,nullptr));
    auto hr=pump(stream.Get(),local.file,true,optimal,expected,stop,progress);
    if(SUCCEEDED(hr)) hr=stream->Commit(STGC_DEFAULT);
    if(FAILED(hr)) stream->Revert();
    return hr;
  }
  ComPtr<IPortableDeviceResources> resources;
  CHECK(dev.content->Transfer(&resources));
  CHECK(resources->GetStream(object,WPD_RESOURCE_DEFAULT,STGM_READ,&optimal,&stream));
  const auto partial=std::wstring(path)+L".lsu-part";
  local.file=CreateFileW(partial.c_str(),GENERIC_WRITE,0,nullptr,CREATE_NEW,FILE_FLAG_SEQUENTIAL_SCAN,nullptr);
  if(local.file==INVALID_HANDLE_VALUE) return HRESULT_FROM_WIN32(GetLastError());
  auto hr=pump(stream.Get(),local.file,false,optimal,expected,stop,progress);
  if(SUCCEEDED(hr) && !FlushFileBuffers(local.file)) hr=HRESULT_FROM_WIN32(GetLastError());
  local.close();
  if(SUCCEEDED(hr) && !MoveFileExW(partial.c_str(),path,MOVEFILE_WRITE_THROUGH)) hr=HRESULT_FROM_WIN32(GetLastError());
  if(FAILED(hr)) DeleteFileW(partial.c_str());
  return hr;
}
} // namespace

extern "C" __declspec(dllexport) HRESULT LsuMtpList(LPCWSTR id,LPCWSTR parent,Row row) {
  Apartment com;
  CHECK(com.result);
  if(!*id) return enumerate(row);
  Device dev;
  CHECK(dev.open(id,false));
  return dev.list(*parent ? parent : WPD_DEVICE_OBJECT_ID,row);
}
extern "C" __declspec(dllexport) HRESULT LsuMtpFolder(LPCWSTR id, LPCWSTR parent, LPCWSTR name, LPCWSTR deleteId) {
  if (!id || !*id || !parent || !*parent || !wcscmp(parent, WPD_DEVICE_OBJECT_ID) ||
      !name || !*name || wcspbrk(name, L"\\/:<>\"|?*") || !wcscmp(name, L".") || !wcscmp(name, L"..") ||
      (deleteId && (!*deleteId || !wcscmp(deleteId, parent)))) return E_INVALIDARG;
  Apartment com;
  CHECK(com.result);
  Device dev;
  CHECK(dev.open(id, true));
  return deleteId ? dev.deleteEmptyFolder(parent, name, deleteId) : dev.createFolder(parent, name);
}

struct FileJob { LPCWSTR object; LPCWSTR path; LPCWSTR name; UINT64 size; };
using Notify = void (*)(UINT32,UINT64,UINT64);
extern "C" __declspec(dllexport) HRESULT LsuMtpBatch(LPCWSTR id,const FileJob* jobs,UINT32 count,
 int upload,volatile LONG* stop,UINT32* completed,Notify notify) {
  *completed=0;
  Apartment com;
  CHECK(com.result);
  Device dev;
  CHECK(dev.open(id,upload!=0));
  for(UINT32 i=0;i<count;i++){
    if(InterlockedCompareExchange(stop,0,0)) return HRESULT_FROM_WIN32(ERROR_CANCELLED);
    const auto& item=jobs[i];
    notify(i,0,item.size);
    CHECK(transfer(dev,item.object,item.path,item.name,upload!=0,item.size,stop,
        [i,notify](UINT64 n,UINT64 total){notify(i,n,total);}));
    *completed=i+1;
  }
  return S_OK;
}
extern "C" __declspec(dllexport) void LsuMtpCancel(volatile LONG* stop){ InterlockedExchange(stop,1); }
