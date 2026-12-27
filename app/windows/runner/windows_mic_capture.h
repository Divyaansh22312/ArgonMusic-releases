#pragma once

#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#include <windows.h>
#include <mmsystem.h>

#include <algorithm>
#include <atomic>
#include <memory>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

#pragma comment(lib, "winmm.lib")

static constexpr UINT kWmMicCaptureDone = WM_APP + 0x517;

// Native Windows WinMM microphone PCM capture (16kHz mono 16-bit signed)
// handling the `com.argonmusic.player/system` MethodChannel on desktop.
class WindowsMicCapture {
 public:
  struct CaptureCallbackPayload {
    std::shared_ptr<flutter::MethodResult<flutter::EncodableValue>> result;
    bool ok = false;
    std::string error_code;
    std::string error_msg;
    std::vector<int16_t> samples;
  };

  static WindowsMicCapture& Instance() {
    static WindowsMicCapture instance;
    return instance;
  }

  bool HandleWindowMessage(HWND hwnd, UINT message, WPARAM wparam, LPARAM lparam) {
    if (message == kWmMicCaptureDone && lparam != 0) {
      std::unique_ptr<CaptureCallbackPayload> payload(
          reinterpret_cast<CaptureCallbackPayload*>(lparam));
      if (!payload->result) return true;
      if (!payload->ok) {
        payload->result->Error(payload->error_code, payload->error_msg, flutter::EncodableValue());
      } else {
        flutter::EncodableList list;
        list.reserve(payload->samples.size());
        for (int16_t s : payload->samples) {
          list.push_back(flutter::EncodableValue(static_cast<int32_t>(s)));
        }
        payload->result->Success(flutter::EncodableValue(list));
      }
      return true;
    }
    return false;
  }

  void Initialize(flutter::BinaryMessenger* messenger, HWND hwnd) {
    hwnd_ = hwnd;
    channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
        messenger, "com.argonmusic.player/system",
        &flutter::StandardMethodCodec::GetInstance());

    channel_->SetMethodCallHandler(
        [this](const flutter::MethodCall<flutter::EncodableValue>& call,
               std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
          HandleMethodCall(call, std::move(result));
        });
  }

  void Destroy() {
    StopCapture();
    if (capture_thread_.joinable()) {
      capture_thread_.join();
    }
    channel_.reset();
    hwnd_ = nullptr;
  }

 private:
  WindowsMicCapture() = default;
  ~WindowsMicCapture() { Destroy(); }

  void StopCapture() {
    capturing_.store(false);
  }

  void HandleMethodCall(
      const flutter::MethodCall<flutter::EncodableValue>& call,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
    const auto& method = call.method_name();
    if (method == "checkPermissions" || method == "requestPermissions") {
      flutter::EncodableMap map;
      map[flutter::EncodableValue("notifications")] = flutter::EncodableValue(true);
      map[flutter::EncodableValue("storage")] = flutter::EncodableValue(true);
      map[flutter::EncodableValue("mic")] = flutter::EncodableValue(waveInGetNumDevs() > 0);
      result->Success(flutter::EncodableValue(map));
      return;
    }

    if (method == "stopHumCapture") {
      StopCapture();
      result->Success(flutter::EncodableValue(true));
      return;
    }

    if (method == "startHumCapture") {
      int duration_ms = 5500;
      if (const auto* args = std::get_if<flutter::EncodableMap>(call.arguments())) {
        auto it = args->find(flutter::EncodableValue("durationMs"));
        if (it != args->end()) {
          if (const auto* v = std::get_if<int32_t>(&it->second)) {
            duration_ms = (std::max)(1500, (std::min)(12000, *v));
          } else if (const auto* v64 = std::get_if<int64_t>(&it->second)) {
            duration_ms = static_cast<int>((std::max)(int64_t(1500), (std::min)(int64_t(12000), *v64)));
          }
        }
      }

      if (waveInGetNumDevs() == 0) {
        result->Error("NO_MIC", "No Windows audio input device detected", flutter::EncodableValue());
        return;
      }

      StopCapture();
      if (capture_thread_.joinable()) {
        capture_thread_.join();
      }

      capturing_.store(true);
      auto shared_result = std::shared_ptr<flutter::MethodResult<flutter::EncodableValue>>(std::move(result));
      HWND target_hwnd = hwnd_;
      capture_thread_ = std::thread([this, duration_ms, shared_result, target_hwnd]() {
        const int sample_rate = 16000;
        const int target_samples = (sample_rate * duration_ms) / 1000;
        WAVEFORMATEX wfx = {};
        wfx.wFormatTag = WAVE_FORMAT_PCM;
        wfx.nChannels = 1;
        wfx.nSamplesPerSec = sample_rate;
        wfx.wBitsPerSample = 16;
        wfx.nBlockAlign = 2;
        wfx.nAvgBytesPerSec = sample_rate * 2;

        HWAVEIN hwi = nullptr;
        MMRESULT mm = waveInOpen(&hwi, WAVE_MAPPER, &wfx, 0, 0, CALLBACK_NULL);
        if (mm != MMSYSERR_NOERROR || !hwi) {
          auto* payload = new CaptureCallbackPayload{
              shared_result, false, "MIC_INIT_FAILED", "Failed to open Windows waveIn device", {}};
          capturing_.store(false);
          if (target_hwnd && IsWindow(target_hwnd)) {
            PostMessageW(target_hwnd, kWmMicCaptureDone, 0, reinterpret_cast<LPARAM>(payload));
          } else {
            delete payload;
          }
          return;
        }

        const int buf_frames = 1024;
        const int num_bufs = 4;
        std::vector<std::vector<int16_t>> buffers(num_bufs, std::vector<int16_t>(buf_frames, 0));
        std::vector<WAVEHDR> headers(num_bufs);
        for (int i = 0; i < num_bufs; ++i) {
          headers[i] = {};
          headers[i].lpData = reinterpret_cast<LPSTR>(buffers[i].data());
          headers[i].dwBufferLength = static_cast<DWORD>(buf_frames * sizeof(int16_t));
          waveInPrepareHeader(hwi, &headers[i], sizeof(WAVEHDR));
          waveInAddBuffer(hwi, &headers[i], sizeof(WAVEHDR));
        }

        std::vector<int16_t> collected;
        collected.reserve(target_samples);
        waveInStart(hwi);

        DWORD start_tick = GetTickCount();
        DWORD max_wait_ms = static_cast<DWORD>(duration_ms + 1200);
        while (capturing_.load() &&
               static_cast<int>(collected.size()) < target_samples &&
               (GetTickCount() - start_tick) < max_wait_ms) {
          bool any_ready = false;
          for (int i = 0; i < num_bufs; ++i) {
            if ((headers[i].dwFlags & WHDR_DONE) != 0) {
              any_ready = true;
              DWORD count = headers[i].dwBytesRecorded / sizeof(int16_t);
              for (DWORD s = 0; s < count && static_cast<int>(collected.size()) < target_samples; ++s) {
                collected.push_back(buffers[i][s]);
              }
              headers[i].dwFlags &= ~WHDR_DONE;
              headers[i].dwBytesRecorded = 0;
              if (capturing_.load() && static_cast<int>(collected.size()) < target_samples) {
                waveInAddBuffer(hwi, &headers[i], sizeof(WAVEHDR));
              }
            }
          }
          if (!any_ready) {
            Sleep(15);
          }
        }

        waveInStop(hwi);
        waveInReset(hwi);
        for (int i = 0; i < num_bufs; ++i) {
          waveInUnprepareHeader(hwi, &headers[i], sizeof(WAVEHDR));
        }
        waveInClose(hwi);
        capturing_.store(false);

        auto* payload = new CaptureCallbackPayload{
            shared_result, true, "", "", std::move(collected)};
        if (target_hwnd && IsWindow(target_hwnd)) {
          PostMessageW(target_hwnd, kWmMicCaptureDone, 0, reinterpret_cast<LPARAM>(payload));
        } else {
          delete payload;
        }
      });
      return;
    }

    result->NotImplemented();
  }

  HWND hwnd_ = nullptr;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  std::atomic<bool> capturing_{false};
  std::thread capture_thread_;
};
