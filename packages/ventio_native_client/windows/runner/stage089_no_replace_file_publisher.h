#ifndef RUNNER_STAGE089_NO_REPLACE_FILE_PUBLISHER_H_
#define RUNNER_STAGE089_NO_REPLACE_FILE_PUBLISHER_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>

#include <memory>

// Windows-only method-channel adapter for S089 atomic no-replace publication.
class Stage089NoReplaceFilePublisher {
 public:
  void Register(flutter::BinaryMessenger* messenger);

 private:
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
};

#endif  // RUNNER_STAGE089_NO_REPLACE_FILE_PUBLISHER_H_
