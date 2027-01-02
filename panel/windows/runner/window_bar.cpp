#include "window_bar.h"

#include <flutter/standard_method_codec.h>
#include <shellapi.h>
#include <windowsx.h>

#include <cstdlib>
#include <string>

namespace {

using flutter::EncodableList;
using flutter::EncodableMap;
using flutter::EncodableValue;

// The bar and its buttons as the panel draws them, see `WindowBar.height` and
// `WindowButtonLook.square` in lib/shared/shell/window_bar.dart.
constexpr int kBarHeight = 52;
constexpr int kButtonWidth = 46;

constexpr wchar_t kBarProperty[] = L"TypewriterWindowBar";

constexpr UINT kShowMenuMessage = WM_APP + 1;

int Scaled(HWND window, int size) {
  return MulDiv(size, GetDpiForWindow(window), USER_DEFAULT_SCREEN_DPI);
}

// The height of the edge one resizes a window by.
int EdgeHeight(HWND window) {
  const UINT dpi = GetDpiForWindow(window);
  return GetSystemMetricsForDpi(SM_CYSIZEFRAME, dpi) +
         GetSystemMetricsForDpi(SM_CXPADDEDBORDER, dpi);
}

POINT PointOf(LPARAM lparam) {
  return {GET_X_LPARAM(lparam), GET_Y_LPARAM(lparam)};
}

// Whether the mouse message of now stands for a finger or a pen. Windows marks
// those, and Flutter leaves them out as it hears of the touch itself.
bool IsTouchOrPen() {
  constexpr LPARAM kMark = 0xFF515700;
  constexpr LPARAM kMask = 0xFFFFFF00;
  return (GetMessageExtraInfo() & kMask) == kMark;
}

// Leaves a line free at an edge with a taskbar that hides itself, which the
// pointer could not call back otherwise.
void LeaveHiddenTaskbar(HWND window, RECT& area) {
  constexpr LONG kLine = 2;
  MONITORINFO monitor{sizeof(monitor)};
  if (!GetMonitorInfo(MonitorFromWindow(window, MONITOR_DEFAULTTONEAREST),
                      &monitor)) {
    return;
  }
  auto hides_at = [&](UINT edge) {
    APPBARDATA bar{sizeof(bar)};
    bar.uEdge = edge;
    bar.rc = monitor.rcMonitor;
    return SHAppBarMessage(ABM_GETAUTOHIDEBAREX, &bar) != 0;
  };
  if (hides_at(ABE_TOP)) area.top += kLine;
  if (hides_at(ABE_BOTTOM)) area.bottom -= kLine;
  if (hides_at(ABE_LEFT)) area.left += kLine;
  if (hides_at(ABE_RIGHT)) area.right -= kLine;
}

}  // namespace

WindowBar::WindowBar(HWND window) : window_(window) {}

void WindowBar::ReplaceCaption() {
  SetWindowPos(window_, nullptr, 0, 0, 0, 0,
               SWP_FRAMECHANGED | SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER |
                   SWP_NOACTIVATE);
}

WindowBar::~WindowBar() {
  if (view_ == nullptr) return;
  SetWindowLongPtr(view_, GWLP_WNDPROC,
                   reinterpret_cast<LONG_PTR>(view_proc_));
  RemoveProp(view_, kBarProperty);
}

void WindowBar::Attach(HWND view, flutter::BinaryMessenger* messenger) {
  view_ = view;
  SetProp(view, kBarProperty, this);
  view_proc_ = reinterpret_cast<WNDPROC>(SetWindowLongPtr(
      view, GWLP_WNDPROC, reinterpret_cast<LONG_PTR>(&WindowBar::ViewProc)));

  channel_ = std::make_unique<flutter::MethodChannel<EncodableValue>>(
      messenger, "typewriter/window_bar",
      &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler(
      [this](const auto& call, auto result) { HandleCall(call, *result); });
}

void WindowBar::HandleCall(const flutter::MethodCall<EncodableValue>& call,
                           flutter::MethodResult<EncodableValue>& result) {
  const std::string& method = call.method_name();
  if (method == "controls") {
    result.Success(Controls());
    return;
  }
  if (method == "drag") {
    Drag();
  } else if (method == "click") {
    Click();
  } else if (method == "maximize") {
    ToggleMaximized();
  } else if (method == "menu") {
    PostMessage(window_, kShowMenuMessage, 0, 0);
  } else if (method == "minimize") {
    PostMessage(window_, WM_SYSCOMMAND, SC_MINIMIZE, 0);
  } else if (method == "close") {
    PostMessage(window_, WM_SYSCOMMAND, SC_CLOSE, 0);
  } else {
    result.NotImplemented();
    return;
  }
  result.Success();
}

EncodableValue WindowBar::Controls() const {
  return EncodableValue(EncodableMap{
      {EncodableValue("look"), EncodableValue("square")},
      {EncodableValue("right"),
       EncodableValue(EncodableList{EncodableValue("minimize"),
                                    EncodableValue("maximize"),
                                    EncodableValue("close")})},
      {EncodableValue("maximized"), EncodableValue(IsZoomed(window_) != FALSE)},
      {EncodableValue("active"), EncodableValue(active_)},
  });
}

void WindowBar::Tell() {
  if (!channel_) return;
  channel_->InvokeMethod("controls",
                         std::make_unique<EncodableValue>(Controls()));
}

std::optional<LRESULT> WindowBar::HandleMessage(UINT message, WPARAM wparam,
                                                LPARAM lparam) {
  switch (message) {
    case WM_NCCALCSIZE:
      return TakeCaptionAway(wparam, lparam);
    case WM_NCHITTEST:
      return HitTest(lparam);

    case WM_SIZE:
      if (wparam == SIZE_MAXIMIZED || wparam == SIZE_RESTORED) Tell();
      return std::nullopt;
    case WM_ACTIVATE:
      active_ = LOWORD(wparam) != WA_INACTIVE;
      Tell();
      return std::nullopt;
    case kShowMenuMessage:
      ShowMenu();
      return 0;

    // Windows shows its layouts for a window at the maximize button of a frame.
    // So that button is one for Windows, and Flutter hears of it here.
    case WM_NCMOUSEMOVE:
      if (wparam == HTMAXBUTTON) {
        on_maximize_ = true;
        TRACKMOUSEEVENT leave{sizeof(leave), TME_LEAVE | TME_NONCLIENT, window_,
                              0};
        TrackMouseEvent(&leave);
        PassToView(WM_MOUSEMOVE, 0, lparam);
      } else if (on_maximize_) {
        on_maximize_ = false;
        PassToView(WM_MOUSELEAVE, 0, lparam);
      }
      return std::nullopt;
    case WM_NCMOUSELEAVE:
      if (on_maximize_) {
        on_maximize_ = false;
        PassToView(WM_MOUSELEAVE, 0, lparam);
      }
      return std::nullopt;
    case WM_NCLBUTTONDOWN:
    case WM_NCLBUTTONDBLCLK:
      if (wparam != HTMAXBUTTON) return std::nullopt;
      // Flutter captures the pointer now and hears the rest by itself.
      PassToView(WM_LBUTTONDOWN, MK_LBUTTON, lparam);
      return 0;
    case WM_NCLBUTTONUP:
      if (wparam != HTMAXBUTTON) return std::nullopt;
      // The frame has the whole touch, so nothing of it reaches Flutter.
      if (IsTouchOrPen()) ToggleMaximized();
      return 0;
  }
  return std::nullopt;
}

LRESULT WindowBar::TakeCaptionAway(WPARAM wparam, LPARAM lparam) {
  // Both kinds of |lparam| start with the area of the window, which becomes the
  // area inside its frame.
  RECT& area = *reinterpret_cast<RECT*>(lparam);
  const LONG top = area.top;
  const LRESULT result = DefWindowProc(window_, WM_NCCALCSIZE, wparam, lparam);
  if (result != 0) return result;
  area.top = top;
  if (IsZoomed(window_)) {
    // A maximized window reaches past its screen by its edges.
    area.top += EdgeHeight(window_);
    LeaveHiddenTaskbar(window_, area);
  }
  return 0;
}

LRESULT WindowBar::HitTest(LPARAM lparam) const {
  const LRESULT hit = DefWindowProc(window_, WM_NCHITTEST, 0, lparam);
  if (hit != HTCLIENT) return hit;
  const POINT point = PointOf(lparam);
  if (IsOnMaximize(point)) return HTMAXBUTTON;
  RECT window;
  GetWindowRect(window_, &window);
  // The other buttons reach up to the edge as well.
  const bool on_buttons =
      point.x >= window.right - Scaled(window_, 3 * kButtonWidth);
  const bool on_edge = !IsZoomed(window_) && !on_buttons &&
                       point.y < window.top + EdgeHeight(window_);
  return on_edge ? HTTOP : HTCLIENT;
}

bool WindowBar::IsOnMaximize(POINT point) const {
  RECT area;
  GetClientRect(window_, &area);
  ScreenToClient(window_, &point);
  return point.y >= 0 && point.y < Scaled(window_, kBarHeight) &&
         point.x >= area.right - Scaled(window_, 2 * kButtonWidth) &&
         point.x < area.right - Scaled(window_, kButtonWidth);
}

// Gives the view a message of the frame, whose |lparam| is a place on the
// screen.
void WindowBar::PassToView(UINT message, WPARAM wparam, LPARAM lparam) {
  if (view_ == nullptr) return;
  POINT point = PointOf(lparam);
  ScreenToClient(view_, &point);
  CallWindowProc(view_proc_, view_, message, wparam,
                 MAKELPARAM(point.x, point.y));
}

// static
LRESULT CALLBACK WindowBar::ViewProc(HWND view, UINT message, WPARAM wparam,
                                     LPARAM lparam) noexcept {
  auto* bar = static_cast<WindowBar*>(GetProp(view, kBarProperty));
  if (bar == nullptr) return DefWindowProc(view, message, wparam, lparam);
  // The view covers the window, so it lets the frame have what belongs to it.
  if (message == WM_NCHITTEST && bar->HitTest(lparam) != HTCLIENT) {
    return HTTRANSPARENT;
  }
  // To Windows the pointer left the view for the maximize button. To Flutter it
  // did not.
  if (message == WM_MOUSELEAVE && bar->on_maximize_) return 0;
  return CallWindowProc(bar->view_proc_, view, message, wparam, lparam);
}

void WindowBar::Drag() {
  // By touch there is no button down, and Windows would wait for one.
  if (GetKeyState(VK_LBUTTON) >= 0) return;
  POINT point;
  GetCursorPos(&point);
  const LPARAM place = MAKELPARAM(point.x, point.y);
  // Windows keeps the rest of the press, so Flutter has to hear that it ended.
  PassToView(WM_LBUTTONUP, 0, place);
  ReleaseCapture();
  PostMessage(window_, WM_NCLBUTTONDOWN, HTCAPTION, place);
}

// The second click of two maximizes the window, as fast and as near as the
// person chose for a double click.
void WindowBar::Click() {
  POINT point;
  GetCursorPos(&point);
  const DWORD now = GetTickCount();
  const bool second =
      clicked_ && now - clicked_->time <= GetDoubleClickTime() &&
      abs(point.x - clicked_->point.x) <= GetSystemMetrics(SM_CXDOUBLECLK) &&
      abs(point.y - clicked_->point.y) <= GetSystemMetrics(SM_CYDOUBLECLK);
  if (second) {
    clicked_ = std::nullopt;
    ToggleMaximized();
  } else {
    clicked_ = FirstClick{now, point};
  }
}

void WindowBar::ToggleMaximized() {
  PostMessage(window_, WM_SYSCOMMAND,
              IsZoomed(window_) ? SC_RESTORE : SC_MAXIMIZE, 0);
}

void WindowBar::ShowMenu() {
  HMENU menu = GetSystemMenu(window_, FALSE);
  const bool maximized = IsZoomed(window_) != FALSE;
  auto allow = [menu](UINT item, bool allowed) {
    EnableMenuItem(menu, item,
                   MF_BYCOMMAND | (allowed ? MF_ENABLED : MF_GRAYED));
  };
  allow(SC_RESTORE, maximized);
  allow(SC_MOVE, !maximized);
  allow(SC_SIZE, !maximized);
  allow(SC_MAXIMIZE, !maximized);
  SetMenuDefaultItem(menu, SC_CLOSE, FALSE);
  POINT point;
  GetCursorPos(&point);
  const int chosen = TrackPopupMenu(menu, TPM_RETURNCMD, point.x, point.y, 0,
                                    window_, nullptr);
  if (chosen != 0) PostMessage(window_, WM_SYSCOMMAND, chosen, 0);
}
