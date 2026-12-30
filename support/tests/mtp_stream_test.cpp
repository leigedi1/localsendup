// Standalone Windows test. No phone or account is required.
#include "../../app/windows/runner/mtp.cpp"
#include <cstdio>
#define EXPECT(expr) do { if (!(expr)) { std::printf("Failed at line %d\n", __LINE__); return 1; } } while (0)

int main() {
  EXPECT(LsuMtpFolder(L"device", L"folder", L"..", nullptr) == E_INVALIDARG);
  EXPECT(LsuMtpFolder(L"device", L"folder", L"sub\\folder", nullptr) == E_INVALIDARG);
  EXPECT(LsuMtpFolder(L"device", WPD_DEVICE_OBJECT_ID, L"storage", L"id") == E_INVALIDARG);
  EXPECT(LsuMtpFolder(L"device", L"folder", L"same", L"folder") == E_INVALIDARG);
  Apartment com;
  EXPECT(SUCCEEDED(com.result));
  ComPtr<IStream> stream;
  EXPECT(SUCCEEDED(CreateStreamOnHGlobal(nullptr, TRUE, &stream)));
  LocalFile tmp;
  tmp.file = CreateFileW(L"stream-test.tmp", GENERIC_READ | GENERIC_WRITE, 0, nullptr,
                         CREATE_NEW, FILE_ATTRIBUTE_TEMPORARY | FILE_FLAG_DELETE_ON_CLOSE, nullptr);
  EXPECT(tmp.file != INVALID_HANDLE_VALUE);
  constexpr DWORD size = 2 * 1024 * 1024 + 127;
  std::vector<BYTE> source(size), actual(size);
  for (DWORD i = 0; i < size; ++i) source[i] = static_cast<BYTE>((i * 37) ^ (i >> 7));
  DWORD bytes = 0;
  EXPECT(WriteFile(tmp.file, source.data(), size, &bytes, nullptr) && bytes == size);
  auto rewind_file = [&] { return SetFilePointerEx(tmp.file, {}, nullptr, FILE_BEGIN); };
  auto rewind_stream = [&] { return SUCCEEDED(stream->Seek({}, STREAM_SEEK_SET, nullptr)); };
  volatile LONG stop = 0;
  UINT64 last = 0;
  auto report = [&](UINT64 done, UINT64) { last = done; };
  EXPECT(rewind_file());
  EXPECT(pump(stream.Get(), tmp.file, true, 0, size, &stop, report) == S_OK && last == size);
  last = 0;
  EXPECT(rewind_file() && SetEndOfFile(tmp.file) && rewind_stream());
  EXPECT(pump(stream.Get(), tmp.file, false, 10, size, &stop, report) == S_OK && last == size);
  EXPECT(rewind_file() && ReadFile(tmp.file, actual.data(), size, &bytes, nullptr));
  EXPECT(bytes == size && source == actual);
  EXPECT(rewind_stream() && rewind_file());
  EXPECT(pump(stream.Get(), tmp.file, false, MAXDWORD, size + 1, &stop, report) == HRESULT_FROM_WIN32(ERROR_HANDLE_EOF));
  EXPECT(rewind_stream() && rewind_file());
  EXPECT(pump(stream.Get(), tmp.file, false, 0, size - 1, &stop, report) == HRESULT_FROM_WIN32(ERROR_INVALID_DATA));
  LsuMtpCancel(&stop);
  EXPECT(pump(stream.Get(), tmp.file, true, 0, size, &stop, report) == HRESULT_FROM_WIN32(ERROR_CANCELLED));
  std::puts("MTP stream round-trip, short/long source and cancellation passed");
  return 0;
}
