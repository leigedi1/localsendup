// Only open Windows interfaces already owned by WinUSB. Never change the
// handset's MTP/ADB driver, or take over another accessory application's pipe.
#define NOMINMAX
#include <windows.h>
#include <cfgmgr32.h>
#include <setupapi.h>
#include <winusb.h>
#include <usb.h>
#include <cstdint>
#include <string>
#include <vector>
#include <memory>
#include <cwctype>
#include <atomic>
#include <cstring>

namespace {
// Each pending operation owns its event and retains a stable address until
// WinUSB reports completion. Only the direction's worker may reuse a slot.
constexpr unsigned kDepth = 8;
constexpr unsigned kFrame = 16384;
struct Slot {
  OVERLAPPED op{};
  bool pending = false;
  bool prepare() {
    if (!op.hEvent) op.hEvent = CreateEventW(nullptr, TRUE, FALSE, nullptr);
    if (!op.hEvent || !ResetEvent(op.hEvent)) return false;
    HANDLE event = op.hEvent;
    op = {};
    op.hEvent = event;
    return true;
  }
  ~Slot() { if (op.hEvent) CloseHandle(op.hEvent); }
};
struct Device {
  HANDLE file = INVALID_HANDLE_VALUE;
  WINUSB_INTERFACE_HANDLE usb = nullptr;
  UCHAR in = 0, out = 0;
  std::atomic<bool> stopping{false};
  Slot reads[kDepth];
  unsigned char input[kDepth][kFrame];
  unsigned head = 0, posted = 0;
  bool finish(Slot& slot, ULONG& n) {
    if (!slot.pending) return false;
    const BOOL ok = WinUsb_GetOverlappedResult(usb, &slot.op, &n, TRUE);
    slot.pending = false;
    return ok != FALSE;
  }
  void drain() {
    for (unsigned i = 0; i < kDepth; ++i) {
      auto& slot = reads[i];
      if (!slot.pending) continue;
      CancelIoEx(file, &slot.op);
      ULONG ignored = 0;
      finish(slot, ignored);
    }
  }
  ~Device() {
    drain();
    if (usb) WinUsb_Free(usb);
    if (file != INVALID_HANDLE_VALUE) CloseHandle(file);
  }
};
struct List {
  HDEVINFO set = SetupDiGetClassDevsW(nullptr, L"USB", nullptr, DIGCF_ALLCLASSES | DIGCF_PRESENT);
  ~List() {
    if (set != INVALID_HANDLE_VALUE) SetupDiDestroyDeviceInfoList(set);
  }
};
struct Candidate {
  std::wstring id;
  std::vector<GUID> guids;
  bool accessory;
};
std::wstring property(HDEVINFO set, SP_DEVINFO_DATA& dev, DWORD key) {
  wchar_t value[2048] = {};
  DWORD size = 0;
  if (!SetupDiGetDeviceRegistryPropertyW(set, &dev, key, nullptr, reinterpret_cast<PBYTE>(value), sizeof(value),
                                         &size))
    return {};
  std::wstring text(value, size / sizeof(wchar_t));
  for (auto& ch : text) ch = static_cast<wchar_t>(towupper(ch));
  return text;
}
std::vector<GUID> interfaces(HDEVINFO set, SP_DEVINFO_DATA& dev) {
  std::vector<GUID> guids;
  auto key = SetupDiOpenDevRegKey(set, &dev, DICS_FLAG_GLOBAL, 0, DIREG_DEV, KEY_READ);
  if (key != INVALID_HANDLE_VALUE) {
    for (auto name : {L"DeviceInterfaceGUID", L"DeviceInterfaceGUIDs"}) {
      wchar_t value[1026] = {};
      DWORD bytes = 1024 * sizeof(wchar_t);
      if (RegQueryValueExW(key, name, nullptr, nullptr, reinterpret_cast<PBYTE>(value), &bytes) == ERROR_SUCCESS) {
        for (auto p = value; *p; p += wcslen(p) + 1) {
          GUID g;
          if (SUCCEEDED(CLSIDFromString(p, &g))) guids.push_back(g);
        }
      }
    }
    RegCloseKey(key);
  }
  // Custom localsendup AOA GUID + standard Android WinUSB interface.
  guids.push_back({0x6a7e4b91, 0x8d2c, 0x4f1a, {0xb3, 0xe5, 0x91, 0xc2, 0xa4, 0xd8, 0xf0, 0x12}});
  guids.push_back({0xf72fe0d4, 0xcbcb, 0x407d, {0x88, 0x14, 0x9e, 0xd6, 0x73, 0xd0, 0xdd, 0x6b}});
  return guids;
}
std::unique_ptr<Device> open_candidate(Candidate& c) {
  for (auto& guid : c.guids) {
    ULONG length = 0;
    if (CM_Get_Device_Interface_List_SizeW(&length, &guid, c.id.data(), CM_GET_DEVICE_INTERFACE_LIST_PRESENT) !=
            CR_SUCCESS ||
        length < 2 || length > 65536)
      continue;
    std::vector<wchar_t> paths(length + 1);
    if (CM_Get_Device_Interface_ListW(&guid, c.id.data(), paths.data(), length,
                                      CM_GET_DEVICE_INTERFACE_LIST_PRESENT) != CR_SUCCESS)
      continue;
    for (auto path = paths.data(); *path; path += wcslen(path) + 1) {
      auto d = std::make_unique<Device>();
      d->file = CreateFileW(path, GENERIC_READ | GENERIC_WRITE, FILE_SHARE_READ | FILE_SHARE_WRITE, nullptr,
                            OPEN_EXISTING, FILE_FLAG_OVERLAPPED, nullptr);
      if (d->file == INVALID_HANDLE_VALUE || !WinUsb_Initialize(d->file, &d->usb)) continue;
      USB_INTERFACE_DESCRIPTOR desc{};
      if (!WinUsb_QueryInterfaceSettings(d->usb, 0, &desc)) continue;
      if (!c.accessory) {
        if (desc.bInterfaceClass == 0xff && desc.bInterfaceSubClass == 0x42 && desc.bInterfaceProtocol == 1)
          return d;
        continue;
      }
      if (desc.bInterfaceNumber != 0 || desc.bInterfaceClass != 0xff || desc.bInterfaceSubClass == 0x42) continue;
      for (UCHAR i = 0; i < desc.bNumEndpoints; i++) {
        WINUSB_PIPE_INFORMATION info{};
        if (WinUsb_QueryPipe(d->usb, 0, i, &info) && info.PipeType == UsbdPipeTypeBulk) {
          (info.PipeId & 0x80 ? d->in : d->out) = info.PipeId;
        }
      }
      if (!d->in || !d->out) continue;
      ULONG read_timeout = 0, write_timeout = 30000;
      UCHAR enable = TRUE, disable = FALSE;
      WinUsb_SetPipePolicy(d->usb, d->in, AUTO_CLEAR_STALL, sizeof(UCHAR), &enable);
      WinUsb_SetPipePolicy(d->usb, d->in, ALLOW_PARTIAL_READS, sizeof(UCHAR), &enable);
      WinUsb_SetPipePolicy(d->usb, d->out, AUTO_CLEAR_STALL, sizeof(UCHAR), &enable);
      WinUsb_SetPipePolicy(d->usb, d->out, SHORT_PACKET_TERMINATE, sizeof(UCHAR), &disable);
      if (WinUsb_SetPipePolicy(d->usb, d->in, PIPE_TRANSFER_TIMEOUT, sizeof(ULONG), &read_timeout) &&
          WinUsb_SetPipePolicy(d->usb, d->out, PIPE_TRANSFER_TIMEOUT, sizeof(ULONG), &write_timeout))
        return d;
    }
  }
  return {};
}
bool control(Device& d, UCHAR request, USHORT index, unsigned char* data, USHORT len) {
  WINUSB_SETUP_PACKET setup{};
  setup.RequestType = request == 51 ? 0xc0 : 0x40;
  setup.Request = request;
  setup.Index = index;
  setup.Length = len;
  ULONG n = 0;
  return WinUsb_ControlTransfer(d.usb, setup, data, len, &n, nullptr) && n == len;
}
bool negotiate(Device& d) {
  unsigned char version[2] = {};
  if (!control(d, 51, 0, version, 2) || version[0] == 0 || version[1] != 0) return false;
  Sleep(15);
  // WinUSB probes the control-transfer buffer for write access even for
  // outbound vendor requests. String literals can fail with ERROR_NOACCESS.
  char fields[][64] = {"localsendup", "localsendup USB", "Encrypted file transfer",
                       "1.0", "https://local.wole110.me", "LSU-1"};
  for (USHORT i = 0; i < 6; ++i) {
    auto data = reinterpret_cast<unsigned char*>(fields[i]);
    if (!control(d, 52, i, data, static_cast<USHORT>(strlen(fields[i]) + 1))) return false;
  }
  Sleep(15);
  return control(d, 53, 0, nullptr, 0);
}
}  // namespace
// 0 absent, -1 available, -2 another process owns the interface,
// -3 unsupported, -4 awaiting re-enumeration, -5 driver missing, -6 ambiguous.
extern "C" int lsu_find_device(int64_t approved, void** output, wchar_t* id, int64_t (*key)(const wchar_t*)) {
  try {
    List list;
    std::vector<Candidate> devices, accessories;
    bool missing = false;
    if (list.set == INVALID_HANDLE_VALUE) return 0;
    for (DWORD i = 0;; i++) {
      SP_DEVINFO_DATA dev{};
      dev.cbSize = sizeof(dev);
      if (!SetupDiEnumDeviceInfo(list.set, i, &dev)) break;
      wchar_t instance[MAX_DEVICE_ID_LEN] = {};
      if (CM_Get_Device_IDW(dev.DevInst, instance, MAX_DEVICE_ID_LEN, 0) != CR_SUCCESS) continue;
      const auto hw = property(list.set, dev, SPDRP_HARDWAREID);
      bool aoa = false;
      for (auto pid : {L"2D00", L"2D01", L"2D04", L"2D05"})
        if (hw.find(std::wstring(L"VID_18D1&PID_") + pid) != std::wstring::npos) aoa = true;
      if (aoa && hw.find(L"&MI_") != std::wstring::npos && hw.find(L"&MI_00") == std::wstring::npos) continue;
      if (!aoa &&
          property(list.set, dev, SPDRP_COMPATIBLEIDS).find(L"CLASS_FF&SUBCLASS_42&PROT_01") == std::wstring::npos)
        continue;
      const auto svc = property(list.set, dev, SPDRP_SERVICE);
      if (wcscmp(svc.c_str(), L"WINUSB") != 0) {
        if (aoa && wcscmp(svc.c_str(), L"USBCCGP") != 0) missing = true;
        continue;
      }
      (aoa ? accessories : devices).push_back({instance, interfaces(list.set, dev), aoa});
    }
    if (accessories.size() > 1) return -6;
    if (accessories.size() == 1) {
      auto d = open_candidate(accessories[0]);
      if (!d) return -2;
      *output = d.release();
      return 1;
    }
    if (missing) return -5;
    if (devices.size() > 1) return -6;
    if (devices.empty()) return 0;
    auto& c = devices[0];
    wcscpy_s(id, MAX_DEVICE_ID_LEN, c.id.c_str());
    if (approved <= 0 || approved != key(id)) return -1;
    auto d = open_candidate(c);
    if (!d) return -2;
    return negotiate(*d) ? -4 : -3;
  } catch (...) {
    return -3;
  }
}
// Prepost reads, but consume completions in submission order. Short packets
// delimit transfers; the Rust decoder also handles split/coalesced frames.
extern "C" int lsu_read(Device* d, unsigned char* data, ULONG capacity) {
  if (capacity < kFrame) return -1;
  while (d->posted < kDepth) {
    unsigned i = (d->head + d->posted) % kDepth;
    auto& slot = d->reads[i];
    if (d->stopping.load() || !slot.prepare()) return -1;
    if (!WinUsb_ReadPipe(d->usb, d->in, d->input[i], kFrame, nullptr, &slot.op) &&
        GetLastError() != ERROR_IO_PENDING) return -1;
    slot.pending = true;
    ++d->posted;
    if (d->stopping.load()) return -1;
  }
  ULONG n = 0;
  if (!d->finish(d->reads[d->head], n) || n > kFrame) return -1;
  memcpy(data, d->input[d->head], n);
  d->head = (d->head + 1) % kDepth;
  --d->posted;
  return static_cast<int>(n);
}

// Keep writes on their dedicated thread. The AOA peer consumes short
// transfers serially; overlapping writes added latency on the test device.
extern "C" int lsu_write(Device* d, const unsigned char* data, ULONG size) {
  if (d->stopping.load() || !size || size > kFrame) return 0;
  ULONG n = 0;
  return WinUsb_WritePipe(d->usb, d->out, const_cast<unsigned char*>(data), size, &n, nullptr) && n == size ? 1 : 0;
}
extern "C" void lsu_abort(Device* d) {
  if (!d) return;
  d->stopping.store(true);
  if (d->usb) {
    if (d->in) WinUsb_AbortPipe(d->usb, d->in);
    if (d->out) WinUsb_AbortPipe(d->usb, d->out);
  }
  if (d->file != INVALID_HANDLE_VALUE) {
    CancelIoEx(d->file, nullptr);
  }
}
extern "C" void lsu_release(Device* d) { delete d; }
