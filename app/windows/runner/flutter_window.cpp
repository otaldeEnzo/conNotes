#include "flutter_window.h"

#include <optional>

#include "flutter/generated_plugin_registrant.h"

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

#include <commctrl.h>
#include <vector>
#include <cstring>
#include "flutter/binary_messenger.h"
#include "flutter/method_channel.h"
#include "flutter/standard_method_codec.h"
#pragma comment(lib, "comctl32.lib")

#ifndef WM_TABLET_QUERYSYSTEMGESTURESTATUS
#define WM_TABLET_QUERYSYSTEMGESTURESTATUS 0x02CC
#endif
#ifndef TABLET_DISABLE_PRESSANDHOLD
#define TABLET_DISABLE_PRESSANDHOLD 0x00000001
#endif
#ifndef TABLET_DISABLE_PENTAPFEEDBACK
#define TABLET_DISABLE_PENTAPFEEDBACK 0x00000008
#endif
#ifndef TABLET_DISABLE_PENBARRELFEEDBACK
#define TABLET_DISABLE_PENBARRELFEEDBACK 0x00000010
#endif
#ifndef TABLET_DISABLE_TOUCHUIFORCEON
#define TABLET_DISABLE_TOUCHUIFORCEON 0x00000100
#endif
#ifndef TABLET_DISABLE_TOUCHUIFORCEOFF
#define TABLET_DISABLE_TOUCHUIFORCEOFF 0x00000200
#endif
#ifndef TABLET_DISABLE_TOUCHSWITCH
#define TABLET_DISABLE_TOUCHSWITCH 0x00000400
#endif
#ifndef TABLET_DISABLE_FLICKS
#define TABLET_DISABLE_FLICKS 0x00010000
#endif
#ifndef TABLET_ENABLE_MULTITOUCHDATA
#define TABLET_ENABLE_MULTITOUCHDATA 0x01000000
#endif

#define TABLET_FLAGS_ALL_DISABLED ( \
    TABLET_DISABLE_PRESSANDHOLD | \
    TABLET_DISABLE_PENTAPFEEDBACK | \
    TABLET_DISABLE_PENBARRELFEEDBACK | \
    TABLET_DISABLE_TOUCHUIFORCEON | \
    TABLET_DISABLE_TOUCHUIFORCEOFF | \
    TABLET_DISABLE_TOUCHSWITCH | \
    TABLET_DISABLE_FLICKS | \
    TABLET_ENABLE_MULTITOUCHDATA)

extern "C" {
  struct StylusNativeState {
    bool is_contact;
    bool is_barrel_primary_pressed;
    bool is_barrel_secondary_pressed;
    bool is_inverted_eraser;
    float pressure;
    int32_t tilt_x;
    int32_t tilt_y;
    uint32_t button_count;
  };

  StylusNativeState g_stylus_state = {0};

  __declspec(dllexport) StylusNativeState* getStylusRealtimeState() {
    return &g_stylus_state;
  }

  __declspec(dllexport) uint32_t connotes_query_stylus_caps() {
    return g_stylus_state.button_count > 0 ? g_stylus_state.button_count : 2;
  }
}

// Ponteiro global para o messenger do Flutter Engine (para enviar eventos ao Dart)
static flutter::BinaryMessenger* g_messenger = nullptr;

// Envia o estado atual dos botões ao Dart via MethodChannel
static void SendStylusStateToFlutter() {
  if (!g_messenger) return;

  // Serialização manual em Standard Message Codec (formato binário simples do Flutter)
  // Monta um mapa: {"b1": bool, "b2": bool, "eraser": bool}
  std::vector<uint8_t> buffer;
  // Tipo: kMap = 13
  buffer.push_back(13);
  // Número de entradas: 3 (uint32 big-endian)
  buffer.push_back(0); buffer.push_back(0); buffer.push_back(0); buffer.push_back(3);

  auto push_bool_entry = [&](const char* key, bool value) {
    // key: kString = 7
    buffer.push_back(7);
    size_t len = strlen(key);
    buffer.push_back((uint8_t)len);
    for (size_t i = 0; i < len; i++) buffer.push_back((uint8_t)key[i]);
    // value: kTrue = 1, kFalse = 2
    buffer.push_back(value ? 1 : 2);
  };

  push_bool_entry("b1", g_stylus_state.is_barrel_primary_pressed);
  push_bool_entry("b2", g_stylus_state.is_barrel_secondary_pressed);
  push_bool_entry("eraser", g_stylus_state.is_inverted_eraser);

  auto data = std::make_unique<std::vector<uint8_t>>(std::move(buffer));
  g_messenger->Send(
    "connotes/stylus_state",
    data->data(), data->size(),
    nullptr
  );
}

static LRESULT CALLBACK FlutterChildSubclassProc(
    HWND hWnd, UINT uMsg, WPARAM wParam, LPARAM lParam,
    UINT_PTR uIdSubclass, DWORD_PTR dwRefData) {

  if (uMsg == WM_TABLET_QUERYSYSTEMGESTURESTATUS) {
    return TABLET_FLAGS_ALL_DISABLED;
  }

  if (uMsg == WM_POINTERDOWN || uMsg == WM_POINTERUPDATE || 
      uMsg == WM_POINTERUP || uMsg == WM_POINTERENTER || uMsg == WM_POINTERLEAVE) {
    
    POINTER_INFO pointerInfo = {0};
    uint32_t pointerId = GET_POINTERID_WPARAM(wParam);
    
    if (GetPointerInfo(pointerId, &pointerInfo)) {
      if (pointerInfo.pointerType == PT_PEN) {
        POINTER_PEN_INFO penInfo = {0};
        if (GetPointerPenInfo(pointerId, &penInfo)) {
          // Log detalhado no DebugView / Output do Visual Studio (apenas Debug)
#ifdef _DEBUG
          char debugBuf[128];
          sprintf_s(debugBuf, "[conNotes Stylus] penFlags: 0x%08X | pointerFlags: 0x%08X\n", 
                    penInfo.penFlags, penInfo.pointerInfo.pointerFlags);
          OutputDebugStringA(debugBuf);
#endif

          // Botão 1 (Inferior): PEN_FLAG_BARREL
          bool new_b1 = (penInfo.penFlags & PEN_FLAG_BARREL) != 0;
          
          // Botão 2 (Superior): PEN_FLAG_INVERTED ou mapeamento como PEN_FLAG_ERASER pelo driver da mesa
          bool new_b2 = ((penInfo.penFlags & PEN_FLAG_INVERTED) != 0) || 
                        (((penInfo.penFlags & PEN_FLAG_ERASER) != 0) && !new_b1);
          
          // Borracha física dedicada (se não for acionada em conjunto como botão lateral)
          bool new_eraser = ((penInfo.penFlags & PEN_FLAG_ERASER) != 0) && !new_b2;

          bool changed = (new_b1 != g_stylus_state.is_barrel_primary_pressed) ||
                         (new_b2 != g_stylus_state.is_barrel_secondary_pressed) ||
                         (new_eraser != g_stylus_state.is_inverted_eraser);

          g_stylus_state.is_contact = (penInfo.pointerInfo.pointerFlags & POINTER_FLAG_INCONTACT) != 0;
          g_stylus_state.is_barrel_primary_pressed = new_b1;
          g_stylus_state.is_barrel_secondary_pressed = new_b2;
          g_stylus_state.is_inverted_eraser = new_eraser;
          g_stylus_state.pressure = (float)penInfo.pressure / 1024.0f;
          g_stylus_state.tilt_x = penInfo.tiltX;
          g_stylus_state.tilt_y = penInfo.tiltY;
          g_stylus_state.button_count = 2;

          if (changed) {
            SendStylusStateToFlutter();
          }
        }
      }
    }
  }

  return DefSubclassProc(hWnd, uMsg, wParam, lParam);
}

static constexpr const wchar_t kWindowBoundsRegKey[] = L"Software\\conNotes\\WindowBounds";
static bool g_bounds_restored = false;

static void SaveWindowBoundsToRegistry(HWND hwnd) {
  if (!hwnd || !g_bounds_restored || !IsWindowVisible(hwnd) || IsIconic(hwnd)) {
    return;
  }
  HKEY hKey = nullptr;
  if (RegCreateKeyExW(HKEY_CURRENT_USER, kWindowBoundsRegKey, 0, nullptr,
                      REG_OPTION_NON_VOLATILE, KEY_WRITE, nullptr, &hKey, nullptr) != ERROR_SUCCESS) {
    return;
  }
  const DWORD maximized = (IsZoomed(hwnd) != FALSE) ? 1 : 0;
  RegSetValueExW(hKey, L"maximized", 0, REG_DWORD, reinterpret_cast<const BYTE*>(&maximized), sizeof(DWORD));

  if (!maximized) {
    RECT r{};
    if (GetWindowRect(hwnd, &r)) {
      const DWORD x = static_cast<DWORD>(static_cast<int32_t>(r.left));
      const DWORD y = static_cast<DWORD>(static_cast<int32_t>(r.top));
      const DWORD w = static_cast<DWORD>(static_cast<int32_t>(r.right - r.left));
      const DWORD h = static_cast<DWORD>(static_cast<int32_t>(r.bottom - r.top));
      if (static_cast<int32_t>(w) >= 800 && static_cast<int32_t>(h) >= 550) {
        RegSetValueExW(hKey, L"x", 0, REG_DWORD, reinterpret_cast<const BYTE*>(&x), sizeof(DWORD));
        RegSetValueExW(hKey, L"y", 0, REG_DWORD, reinterpret_cast<const BYTE*>(&y), sizeof(DWORD));
        RegSetValueExW(hKey, L"width", 0, REG_DWORD, reinterpret_cast<const BYTE*>(&w), sizeof(DWORD));
        RegSetValueExW(hKey, L"height", 0, REG_DWORD, reinterpret_cast<const BYTE*>(&h), sizeof(DWORD));
      }
    }
  }
  RegCloseKey(hKey);
}

static bool LoadAndApplyWindowBoundsFromRegistry(HWND hwnd, bool* out_maximized) {
  if (out_maximized) *out_maximized = false;
  if (!hwnd) return false;
  HKEY hKey = nullptr;
  if (RegOpenKeyExW(HKEY_CURRENT_USER, kWindowBoundsRegKey, 0, KEY_READ, &hKey) != ERROR_SUCCESS) {
    return false;
  }
  auto read_int = [&](const wchar_t* name, int* out_val) -> bool {
    DWORD val = 0;
    DWORD size = sizeof(DWORD);
    DWORD type = 0;
    if (RegQueryValueExW(hKey, name, nullptr, &type, reinterpret_cast<BYTE*>(&val), &size) == ERROR_SUCCESS &&
        type == REG_DWORD) {
      *out_val = static_cast<int>(static_cast<int32_t>(val));
      return true;
    }
    return false;
  };
  int x = 0, y = 0, w = 0, h = 0, max_val = 0;
  const bool has_rect = read_int(L"x", &x) && read_int(L"y", &y) &&
                        read_int(L"width", &w) && read_int(L"height", &h);
  read_int(L"maximized", &max_val);
  RegCloseKey(hKey);

  if (!has_rect || w < 800 || h < 550) {
    return false;
  }
  RECT target{x, y, x + w, y + h};
  HMONITOR mon = MonitorFromRect(&target, MONITOR_DEFAULTTONULL);
  if (!mon) {
    mon = MonitorFromRect(&target, MONITOR_DEFAULTTOPRIMARY);
    MONITORINFO mi{};
    mi.cbSize = sizeof(MONITORINFO);
    if (GetMonitorInfo(mon, &mi)) {
      const RECT& wa = mi.rcWork;
      int max_w = wa.right - wa.left;
      int max_h = wa.bottom - wa.top;
      if (w > max_w) w = max_w;
      if (h > max_h) h = max_h;
      x = wa.left + (max_w - w) / 2;
      y = wa.top + (max_h - h) / 2;
    }
  }
  SetWindowPos(hwnd, nullptr, x, y, w, h, SWP_NOZORDER | SWP_NOACTIVATE);
  if (out_maximized) *out_maximized = (max_val != 0);
  return true;
}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  g_bounds_restored = false;
  bool restore_maximized = false;
  LoadAndApplyWindowBoundsFromRegistry(GetHandle(), &restore_maximized);

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  
  // Registra o messenger para envio de eventos de stylus ao Dart
  g_messenger = flutter_controller_->engine()->messenger();

  // Registra o canal de controle nativo de janela (Minimizar, Maximizar, Fechar, Drag)
  auto window_channel = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      flutter_controller_->engine()->messenger(), "connotes/window_controls",
      &flutter::StandardMethodCodec::GetInstance());

  HWND top_hwnd = GetHandle();
  window_channel->SetMethodCallHandler(
      [top_hwnd](const flutter::MethodCall<flutter::EncodableValue>& call,
                 std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
        if (!top_hwnd) {
          result->Error("NO_WINDOW", "HWND not found");
          return;
        }
        if (call.method_name() == "minimize") {
          ShowWindow(top_hwnd, SW_MINIMIZE);
          result->Success(flutter::EncodableValue(true));
        } else if (call.method_name() == "maximize_or_restore") {
          if (IsZoomed(top_hwnd)) {
            ShowWindow(top_hwnd, SW_RESTORE);
          } else {
            ShowWindow(top_hwnd, SW_MAXIMIZE);
          }
          result->Success(flutter::EncodableValue(IsZoomed(top_hwnd) != FALSE));
        } else if (call.method_name() == "close") {
          PostMessage(top_hwnd, WM_CLOSE, 0, 0);
          result->Success(flutter::EncodableValue(true));
        } else if (call.method_name() == "start_drag") {
          ReleaseCapture();
          SendMessage(top_hwnd, WM_NCLBUTTONDOWN, HTCAPTION, 0);
          result->Success(flutter::EncodableValue(true));
        } else if (call.method_name() == "is_maximized") {
          result->Success(flutter::EncodableValue(IsZoomed(top_hwnd) != FALSE));
        } else if (call.method_name() == "get_window_bounds") {
          const bool is_maximized = IsZoomed(top_hwnd) != FALSE;
          RECT r{};
          bool ok = false;
          if (!is_maximized) {
            ok = GetWindowRect(top_hwnd, &r) != FALSE;
          } else {
            WINDOWPLACEMENT wp{};
            wp.length = sizeof(WINDOWPLACEMENT);
            if (GetWindowPlacement(top_hwnd, &wp)) {
              r = wp.rcNormalPosition;
              // rcNormalPosition is in workspace coordinates; convert to screen coordinates
              HMONITOR mon = MonitorFromWindow(top_hwnd, MONITOR_DEFAULTTONEAREST);
              MONITORINFO mi{};
              mi.cbSize = sizeof(MONITORINFO);
              if (GetMonitorInfo(mon, &mi)) {
                const int dx = mi.rcWork.left - mi.rcMonitor.left;
                const int dy = mi.rcWork.top - mi.rcMonitor.top;
                OffsetRect(&r, dx, dy);
              }
              ok = true;
            }
          }
          if (ok) {
            flutter::EncodableMap bounds;
            bounds[flutter::EncodableValue("x")] = flutter::EncodableValue(static_cast<int>(r.left));
            bounds[flutter::EncodableValue("y")] = flutter::EncodableValue(static_cast<int>(r.top));
            bounds[flutter::EncodableValue("width")] = flutter::EncodableValue(static_cast<int>(r.right - r.left));
            bounds[flutter::EncodableValue("height")] = flutter::EncodableValue(static_cast<int>(r.bottom - r.top));
            bounds[flutter::EncodableValue("maximized")] = flutter::EncodableValue(is_maximized);
            result->Success(flutter::EncodableValue(bounds));
          } else {
            result->Success(flutter::EncodableValue());
          }
        } else if (call.method_name() == "set_window_bounds") {
          const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());
          if (args) {
            auto get_int = [&](const char* key, int fallback) -> int {
              auto it = args->find(flutter::EncodableValue(key));
              if (it != args->end()) {
                if (const auto* v = std::get_if<int>(&it->second)) return *v;
                if (const auto* v64 = std::get_if<int64_t>(&it->second)) return static_cast<int>(*v64);
              }
              return fallback;
            };
            int x = get_int("x", 100);
            int y = get_int("y", 100);
            int w = get_int("width", 1280);
            int h = get_int("height", 720);
            if (w < 800) w = 800;
            if (h < 550) h = 550;

            bool maximized = false;
            auto max_it = args->find(flutter::EncodableValue("maximized"));
            if (max_it != args->end()) {
              if (const auto* b = std::get_if<bool>(&max_it->second)) maximized = *b;
            }

            RECT target{x, y, x + w, y + h};
            HMONITOR mon = MonitorFromRect(&target, MONITOR_DEFAULTTONULL);
            if (!mon) {
              mon = MonitorFromRect(&target, MONITOR_DEFAULTTOPRIMARY);
              MONITORINFO mi{};
              mi.cbSize = sizeof(MONITORINFO);
              if (GetMonitorInfo(mon, &mi)) {
                const RECT& wa = mi.rcWork;
                int max_w = wa.right - wa.left;
                int max_h = wa.bottom - wa.top;
                if (w > max_w) w = max_w;
                if (h > max_h) h = max_h;
                x = wa.left + (max_w - w) / 2;
                y = wa.top + (max_h - h) / 2;
              }
            }

            if (IsZoomed(top_hwnd) && !maximized) {
              ShowWindow(top_hwnd, SW_RESTORE);
            }
            SetWindowPos(top_hwnd, nullptr, x, y, w, h, SWP_NOZORDER | SWP_NOACTIVATE);
            if (maximized && !IsZoomed(top_hwnd)) {
              ShowWindow(top_hwnd, SW_MAXIMIZE);
            }
            result->Success(flutter::EncodableValue(true));
          } else {
            result->Error("INVALID_ARGS", "Expected map arguments");
          }
        } else {
          result->NotImplemented();
        }
      });

  HWND child_window = flutter_controller_->view()->GetNativeWindow();
  SetChildContent(child_window);

  // Subclass the Flutter child view window to intercept tablet gestures directly
  if (child_window) {
    SetWindowSubclass(child_window, FlutterChildSubclassProc, 1001, 0);
  }

  // Permanently disable touch/pen visual feedback circles, bubbles, and delays
  BOOL feedback_disabled = FALSE;
  if (top_hwnd) {
    for (int i = 1; i <= 11; i++) {
      SetWindowFeedbackSetting(top_hwnd, (FEEDBACK_TYPE)i, 0, sizeof(BOOL), &feedback_disabled);
    }
  }
  if (child_window) {
    for (int i = 1; i <= 11; i++) {
      SetWindowFeedbackSetting(child_window, (FEEDBACK_TYPE)i, 0, sizeof(BOOL), &feedback_disabled);
    }
  }

  flutter_controller_->engine()->SetNextFrameCallback([this, restore_maximized]() {
    if (restore_maximized) {
      ShowWindow(GetHandle(), SW_SHOWMAXIMIZED);
    } else {
      this->Show();
    }
    g_bounds_restored = true;
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  g_messenger = nullptr;
  if (flutter_controller_) {
    if (flutter_controller_->view()) {
      HWND child_window = flutter_controller_->view()->GetNativeWindow();
      if (child_window) {
        RemoveWindowSubclass(child_window, FlutterChildSubclassProc, 1001);
      }
    }
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Intercept WM_TABLET_QUERYSYSTEMGESTURESTATUS BEFORE Flutter's top-level window proc
  // to disable press-and-hold delays, flick gestures, barrel, and tap feedback animations.
  if (message == WM_TABLET_QUERYSYSTEMGESTURESTATUS) {
    return TABLET_FLAGS_ALL_DISABLED;
  }

  if (message == WM_MOVE || message == WM_SIZE || message == WM_EXITSIZEMOVE || message == WM_CLOSE) {
    SaveWindowBoundsToRegistry(hwnd);
  }

  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
    // NATIVAMENTE IMPEDINDO O REDIMENSIONAMENTO ABAIXO DE 800x550 NO WINDOWS (Win32 API)
    case WM_GETMINMAXINFO: {
      MINMAXINFO* mmi = reinterpret_cast<MINMAXINFO*>(lparam);
      mmi->ptMinTrackSize.x = 800; // Largura mínima física em pixels
      mmi->ptMinTrackSize.y = 550; // Altura mínima física em pixels
      return 0;
    }
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
