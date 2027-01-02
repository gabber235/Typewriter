#ifndef RUNNER_WINDOW_BAR_H_
#define RUNNER_WINDOW_BAR_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <windows.h>

#include <memory>
#include <optional>

// Lets the top bar of the panel be the title bar of its window.
//
// The Flutter view reaches up to the top edge and draws the buttons. The frame
// at the other edges stays, and with it the shadow and the room one resizes by.
class WindowBar {
 public:
  explicit WindowBar(HWND window);
  ~WindowBar();

  WindowBar(const WindowBar&) = delete;
  WindowBar& operator=(const WindowBar&) = delete;

  // Lets Windows ask for the size of the frame again. The window must pass its
  // messages to HandleMessage by now.
  void ReplaceCaption();

  // Connects the bar to the Flutter |view|, which fills the window.
  void Attach(HWND view, flutter::BinaryMessenger* messenger);

  // Handles a message of the window, or returns nothing for what it leaves to
  // others.
  std::optional<LRESULT> HandleMessage(UINT message, WPARAM wparam,
                                       LPARAM lparam);

 private:
  struct FirstClick {
    DWORD time;
    POINT point;
  };

  static LRESULT CALLBACK ViewProc(HWND view, UINT message, WPARAM wparam,
                                   LPARAM lparam) noexcept;

  void HandleCall(const flutter::MethodCall<flutter::EncodableValue>& call,
                  flutter::MethodResult<flutter::EncodableValue>& result);
  flutter::EncodableValue Controls() const;
  void Tell();

  LRESULT TakeCaptionAway(WPARAM wparam, LPARAM lparam);
  LRESULT HitTest(LPARAM lparam) const;
  bool IsOnMaximize(POINT point) const;
  void PassToView(UINT message, WPARAM wparam, LPARAM lparam);
  void Drag();
  void Click();
  void ToggleMaximized();
  void ShowMenu();

  HWND window_;
  HWND view_ = nullptr;
  WNDPROC view_proc_ = nullptr;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  bool active_ = false;
  std::optional<FirstClick> clicked_;

  // Whether the pointer is on the maximize button, which belongs to the frame.
  bool on_maximize_ = false;
};

#endif  // RUNNER_WINDOW_BAR_H_
