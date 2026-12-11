#include "stage089_no_replace_file_publisher.h"

#include <flutter/standard_method_codec.h>

#include <windows.h>
#include <commdlg.h>
#include <vector>

#include <cstdint>
#include <limits>
#include <string>
#include <variant>

namespace {

bool Utf8ToWide(const std::string& input, std::wstring* output) {
  if (input.empty() || input.find('\0') != std::string::npos ||
      input.size() > static_cast<size_t>(std::numeric_limits<int>::max())) {
    return false;
  }
  const int input_size = static_cast<int>(input.size());
  const int output_size = MultiByteToWideChar(
      CP_UTF8, MB_ERR_INVALID_CHARS, input.data(), input_size, nullptr, 0);
  if (output_size == 0) {
    return false;
  }
  output->resize(static_cast<size_t>(output_size));
  return MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, input.data(),
                             input_size, output->data(), output_size) ==
         output_size;
}

const std::string* ReadPath(const flutter::EncodableMap& arguments,
                            const char* key) {
  const auto entry = arguments.find(flutter::EncodableValue(key));
  if (entry == arguments.end()) {
    return nullptr;
  }
  return std::get_if<std::string>(&entry->second);
}

}  // namespace

void Stage089NoReplaceFilePublisher::Register(
    flutter::BinaryMessenger* messenger) {
  const auto& codec = flutter::StandardMethodCodec::GetInstance();
  channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      messenger, "ventio/stage089_no_replace_publisher", &codec);
  channel_->SetMethodCallHandler(
      [](const flutter::MethodCall<flutter::EncodableValue>& call,
         std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
             result) {
        if (call.method_name() == "chooseReportDestination") {
          const auto* arguments = std::get_if<flutter::EncodableMap>(call.arguments());
          if (!arguments) {
            result->Error("invalid_arguments", "Expected report format and filename.");
            return;
          }
          const auto* name = ReadPath(*arguments, "suggestedName");
          const auto* ext = ReadPath(*arguments, "extension");
          std::wstring wide_name;
          if (!name || !ext || (*ext != "csv" && *ext != "pdf") ||
              !Utf8ToWide(*name, &wide_name) || wide_name.size() >= 32768) {
            result->Error("invalid_arguments", "Invalid report filename.");
            return;
          }
          std::vector<wchar_t> buffer(32768, L'\0');
          wide_name.copy(buffer.data(), wide_name.size());
          OPENFILENAMEW dialog{};
          dialog.lStructSize = sizeof(dialog);
          dialog.hwndOwner = GetActiveWindow();
          dialog.lpstrFilter = *ext == "csv" ? L"CSV files (*.csv)\0*.csv\0\0"
                                               : L"PDF files (*.pdf)\0*.pdf\0\0";
          dialog.lpstrFile = buffer.data();
          dialog.nMaxFile = static_cast<DWORD>(buffer.size());
          dialog.lpstrDefExt = *ext == "csv" ? L"csv" : L"pdf";
          dialog.Flags = OFN_EXPLORER | OFN_PATHMUSTEXIST | OFN_NOCHANGEDIR |
                         OFN_OVERWRITEPROMPT | OFN_HIDEREADONLY;
          if (!GetSaveFileNameW(&dialog)) {
            if (CommDlgExtendedError() == 0) result->Success();
            else result->Error("save_dialog_failed", "Windows Save As failed.");
            return;
          }
          const std::wstring path(buffer.data());
          const int length = WideCharToMultiByte(CP_UTF8, WC_ERR_INVALID_CHARS,
              path.data(), static_cast<int>(path.size()), nullptr, 0, nullptr, nullptr);
          if (length <= 0) {
            result->Error("invalid_path", "The selected path is invalid.");
            return;
          }
          std::string utf8(static_cast<size_t>(length), '\0');
          if (WideCharToMultiByte(CP_UTF8, WC_ERR_INVALID_CHARS,
              path.data(), static_cast<int>(path.size()), utf8.data(), length,
              nullptr, nullptr) != length) {
            result->Error("invalid_path", "The selected path is invalid.");
            return;
          }
          result->Success(flutter::EncodableValue(utf8));
          return;
        }
        if (call.method_name() != "moveFileNoReplace") {
          result->NotImplemented();
          return;
        }
        const auto* arguments =
            std::get_if<flutter::EncodableMap>(call.arguments());
        if (arguments == nullptr) {
          result->Error("invalid_arguments", "Expected source and destination paths.");
          return;
        }
        const auto* source = ReadPath(*arguments, "sourcePath");
        const auto* destination = ReadPath(*arguments, "destinationPath");
        std::wstring wide_source;
        std::wstring wide_destination;
        if (source == nullptr || destination == nullptr ||
            !Utf8ToWide(*source, &wide_source) ||
            !Utf8ToWide(*destination, &wide_destination)) {
          result->Error("invalid_arguments", "Paths must be non-empty UTF-8 strings.");
          return;
        }

        // MoveFileW fails if destinationPath already exists; unlike
        // MoveFileExW with REPLACE_EXISTING, it cannot replace the target.
        if (MoveFileW(wide_source.c_str(), wide_destination.c_str())) {
          result->Success(flutter::EncodableValue(true));
          return;
        }

        const DWORD error = GetLastError();
        if (error == ERROR_ALREADY_EXISTS || error == ERROR_FILE_EXISTS) {
          result->Error("destination_exists", "Export destination already exists.",
                        flutter::EncodableValue(static_cast<int32_t>(error)));
          return;
        }
        result->Error("publish_failed", "Windows could not publish the report file.",
                      flutter::EncodableValue(static_cast<int32_t>(error)));
      });
}
