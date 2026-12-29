// Windows exposes USB4NET, Thunderbolt networking, USB bridges and phone
// tethering as network interfaces. Never infer a cable rating from a USB VID.
#include <winsock2.h>
#include <ws2tcpip.h>
#include <windows.h>
#include <cfgmgr32.h>
#include <devguid.h>
#include <iphlpapi.h>
#include <setupapi.h>
#include <usbioctl.h>

#include <algorithm>
#include <cstdint>
#include <cwctype>
#include <string>
#include <vector>

namespace {
constexpr GUID kHub = {0xf18a0e88, 0xc30c, 0x11d0,
                       {0x88, 0x15, 0x00, 0xa0, 0xc9, 0x06, 0xbe, 0xd8}};

std::wstring InstanceId(DEVINST dev) {
  wchar_t id[MAX_DEVICE_ID_LEN]{};
  if (CM_Get_Device_IDW(dev, id, MAX_DEVICE_ID_LEN, 0) != CR_SUCCESS) return {};
  return id;
}

// Return the negotiated USB signalling class, never the device's advertised
// maximum. USB4NET has no conventional USB hub port and uses NDIS rates.
uint32_t PortSpeed(DEVINST node) {
  for (int depth = 0; depth < 6; depth++) {
    DEVINST parent;
    if (CM_Get_Parent(&parent, node, 0) != CR_SUCCESS) return 0;
    auto id = InstanceId(parent);
    ULONG size = 0;
    if (!id.empty() &&
        CM_Get_Device_Interface_List_SizeW(&size, const_cast<GUID*>(&kHub),
            id.data(), CM_GET_DEVICE_INTERFACE_LIST_PRESENT) == CR_SUCCESS && size > 1) {
      std::vector<wchar_t> path(size);
      ULONG port = 0, bytes = sizeof(port);
      if (CM_Get_Device_Interface_ListW(const_cast<GUID*>(&kHub), id.data(),
              path.data(), size, CM_GET_DEVICE_INTERFACE_LIST_PRESENT) != CR_SUCCESS ||
          CM_Get_DevNode_Registry_PropertyW(node, CM_DRP_ADDRESS, nullptr,
              &port, &bytes, 0) != CR_SUCCESS || port == 0 || port > 255) return 0;
      HANDLE hub = CreateFileW(path.data(), GENERIC_WRITE, FILE_SHARE_READ | FILE_SHARE_WRITE,
                               nullptr, OPEN_EXISTING, 0, nullptr);
      if (hub == INVALID_HANDLE_VALUE) return 0;
      USB_NODE_CONNECTION_INFORMATION_EX_V2 info{};
      info.ConnectionIndex = port;
      info.Length = sizeof(info);
      info.SupportedUsbProtocols.Usb300 = 1;
      DWORD received = 0;
      uint32_t rate = 0;
      if (DeviceIoControl(hub, IOCTL_USB_GET_NODE_CONNECTION_INFORMATION_EX_V2,
              &info, sizeof(info), &info, sizeof(info), &received, nullptr)) {
        if (info.Flags.DeviceIsOperatingAtSuperSpeedPlusOrHigher) rate = 10000;
        else if (info.Flags.DeviceIsOperatingAtSuperSpeedOrHigher) rate = 5000;
      }
      if (!rate) {
        alignas(USB_NODE_CONNECTION_INFORMATION_EX) unsigned char storage[
            sizeof(USB_NODE_CONNECTION_INFORMATION_EX) + sizeof(USB_PIPE_INFO) * 32]{};
        auto* legacy = reinterpret_cast<USB_NODE_CONNECTION_INFORMATION_EX*>(storage);
        legacy->ConnectionIndex = port;
        if (DeviceIoControl(hub, IOCTL_USB_GET_NODE_CONNECTION_INFORMATION_EX,
                legacy, sizeof(storage), legacy, sizeof(storage), &received, nullptr) &&
            legacy->ConnectionStatus == DeviceConnected) {
          if (legacy->Speed == UsbHighSpeed) rate = 480;
          if (legacy->Speed == UsbFullSpeed) rate = 12;
        }
      }
      CloseHandle(hub);
      return rate;
    }
    node = parent;
  }
  return 0;
}

struct Adapter {
  std::wstring guid;
  DEVINST node;
  bool usb;
};

std::vector<Adapter> NetworkNodes() {
  std::vector<Adapter> nodes;
  HDEVINFO set = SetupDiGetClassDevsW(&GUID_DEVCLASS_NET, nullptr, nullptr, DIGCF_PRESENT);
  if (set == INVALID_HANDLE_VALUE) return nodes;
  SP_DEVINFO_DATA item{};
  item.cbSize = sizeof(item);
  for (DWORD i = 0; SetupDiEnumDeviceInfo(set, i, &item); i++) {
    HKEY key = SetupDiOpenDevRegKey(set, &item, DICS_FLAG_GLOBAL, 0, DIREG_DRV, KEY_QUERY_VALUE);
    if (key == INVALID_HANDLE_VALUE) continue;
    wchar_t guid[64]{};
    DWORD bytes = sizeof(guid);
    const auto status = RegGetValueW(key, nullptr, L"NetCfgInstanceId", RRF_RT_REG_SZ,
                                     nullptr, guid, &bytes);
    RegCloseKey(key);
    if (status != ERROR_SUCCESS) continue;
    auto id = InstanceId(item.DevInst);
    nodes.push_back({guid, item.DevInst, id.starts_with(L"USB\\")});
  }
  SetupDiDestroyDeviceInfoList(set);
  return nodes;
}

uint32_t Address(const SOCKET_ADDRESS& address) {
  if (!address.lpSockaddr || address.lpSockaddr->sa_family != AF_INET) return 0;
  return ntohl(reinterpret_cast<const sockaddr_in*>(address.lpSockaddr)->sin_addr.s_addr);
}
}  // namespace

extern "C" __declspec(dllexport) uint32_t LsuRoute(uint32_t ip) {
  DWORD index = 0;
  return GetBestInterface(htonl(ip), &index) == NO_ERROR ? index : 0;
}

// Row layout matches UsbLink.fromRow. Called off the Flutter UI thread.
extern "C" __declspec(dllexport) int LsuUsbLinks(uint32_t* rows, int capacity) {
  ULONG bytes = 16384;
  std::vector<unsigned char> buffer(bytes);
  constexpr ULONG flags = GAA_FLAG_INCLUDE_GATEWAYS | GAA_FLAG_SKIP_DNS_SERVER |
                          GAA_FLAG_SKIP_MULTICAST | GAA_FLAG_SKIP_ANYCAST;
  ULONG result = ERROR_BUFFER_OVERFLOW;
  for (int i = 0; i < 3 && result == ERROR_BUFFER_OVERFLOW; i++) {
    buffer.resize(bytes);
    result = GetAdaptersAddresses(AF_INET, flags, nullptr,
        reinterpret_cast<IP_ADAPTER_ADDRESSES*>(buffer.data()), &bytes);
  }
  if (result == ERROR_NO_DATA) return 0;
  if (result != NO_ERROR) return -1;
  const auto nodes = NetworkNodes();
  int count = 0;
  for (auto* a = reinterpret_cast<IP_ADAPTER_ADDRESSES*>(buffer.data());
       a && count < capacity; a = a->Next) {
    if (a->OperStatus != IfOperStatusUp || a->IfType != IF_TYPE_ETHERNET_CSMACD ||
        !a->AdapterName || !a->Description) continue;
    std::wstring name(a->Description);
    std::transform(name.begin(), name.end(), name.begin(), [](wchar_t c) {
      return static_cast<wchar_t>(std::towupper(c));
    });
    const auto has = [&](const wchar_t* key) { return name.find(key) != std::wstring::npos; };
    const bool direct = has(L"USB4") || has(L"USB 4") || has(L"THUNDERBOLT");
    const bool phone = has(L"RNDIS") || has(L"REMOTE NDIS") || has(L"APPLE MOBILE DEVICE") || has(L"USB NCM");
    std::wstring guid;
    for (const char* p = a->AdapterName; *p; ++p) guid.push_back(static_cast<wchar_t>(*p));
    auto match = std::find_if(nodes.begin(), nodes.end(), [&](const Adapter& n) {
      return _wcsicmp(n.guid.c_str(), guid.c_str()) == 0;
    });
    const bool usb = match != nodes.end() && match->usb;
    if (!usb && !direct && !phone && !has(L"USB")) continue;
    const auto speed = usb ? PortSpeed(match->node) : 0u;
    const auto link = a->TransmitLinkSpeed;
    const auto mbps = link && link <= 1000000000000ULL ? static_cast<uint32_t>(link / 1000000) : 0u;
    for (auto* ip = a->FirstUnicastAddress; ip && count < capacity; ip = ip->Next) {
      const auto local = Address(ip->Address);
      if (!local || ip->OnLinkPrefixLength > 32 || ip->DadState != IpDadStatePreferred) continue;
      auto* row = rows + count++ * 7;
      row[0] = a->IfIndex;
      row[1] = local;
      row[2] = ip->OnLinkPrefixLength;
      row[3] = a->FirstGatewayAddress ? Address(a->FirstGatewayAddress->Address) : 0u;
      row[4] = mbps;
      row[5] = speed;
      row[6] = direct ? 1u : (phone ? 2u : 0u);
    }
  }
  return count;
}

// MTP exposes a WPD interface rather than a network adapter.
DWORD LsuPortableSpeed(LPCWSTR path) {
  wchar_t id[MAX_DEVICE_ID_LEN]{};
  ULONG bytes=sizeof(id);
  DEVPROPTYPE type=0;
  DEVINST node;
  // DEVPKEY_Device_InstanceId (devpkey.h).
  constexpr DEVPROPKEY instanceKey = {{0x78c34fc8,0x104a,0x4aca,{0x9e,0xa4,0x52,0x4d,0x52,0x99,0x6e,0x57}},256};
  if(CM_Get_Device_Interface_PropertyW(path,&instanceKey,&type,
      reinterpret_cast<PBYTE>(id),&bytes,0)!=CR_SUCCESS || type!=DEVPROP_TYPE_STRING ||
      CM_Locate_DevNodeW(&node,id,CM_LOCATE_DEVNODE_NORMAL)!=CR_SUCCESS) return 0;
  return PortSpeed(node);
}
