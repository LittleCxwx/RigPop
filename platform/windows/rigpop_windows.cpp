#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <commctrl.h>
#include <stdint.h>
#include <string>
#include <vector>
#include <cstring>
#include <algorithm>
#include "gdextension_interface.h"

static GDExtensionInterfaceGetProcAddress api;
static GDExtensionClassLibraryPtr library;
static GDExtensionTypeFromVariantConstructorFunc read_int;
static GDExtensionVariantFromTypeConstructorFunc write_int;
static GDExtensionInterfaceVariantGetType variant_type;
static GDExtensionTypeFromVariantConstructorFunc read_string;
static GDExtensionInterfaceStringToUtf16Chars string_chars;
static GDExtensionPtrDestructor destroy_string;
static GDExtensionTypeFromVariantConstructorFunc read_bytes;
static GDExtensionPtrDestructor destroy_bytes;
static GDExtensionPtrBuiltInMethod byte_array_size;
static GDExtensionInterfacePackedByteArrayOperatorIndexConst byte_array_index;
static HHOOK menu_mouse_hook;
static HWND watched_menu;
static bool clicked_outside;
static HHOOK pet_keys_hook;
static bool tracked_keys[256];
static bool tracked_down[256];
struct PetKeyEvent { DWORD time; unsigned int code; };
static PetKeyEvent key_events[256];
static unsigned int key_read, key_write;
static bool typing_enabled;
static HWND typing_focus_window;
static bool typing_down[256];
static unsigned int typing_held, typing_flags;
static uint32_t desk_keys[256], desk_key_pulses;

static bool typing_key(unsigned int key) {
    return (key >= '0' && key <= '9') || (key >= 'A' && key <= 'Z') ||
           (key >= VK_NUMPAD0 && key <= VK_DIVIDE) || (key >= VK_OEM_1 && key <= VK_OEM_3) ||
           (key >= VK_OEM_4 && key <= VK_OEM_8) || key == VK_OEM_102 ||
           (key >= VK_LSHIFT && key <= VK_RMENU) || key == VK_SHIFT || key == VK_CONTROL || key == VK_MENU ||
           key == VK_TAB || key == VK_CAPITAL || key == VK_SPACE || key == VK_BACK || key == VK_RETURN ||
           key == VK_PROCESSKEY || key == VK_PACKET;
}

static unsigned int desk_key_alias(unsigned int key) {
    if (key == VK_LSHIFT || key == VK_RSHIFT) return VK_SHIFT;
    if (key == VK_LCONTROL || key == VK_RCONTROL) return VK_CONTROL;
    if (key == VK_LMENU || key == VK_RMENU) return VK_MENU;
    return key;
}

static bool shortcut_modifiers_down() {
    return ((GetAsyncKeyState(VK_CONTROL) | GetAsyncKeyState(VK_MENU) |
             GetAsyncKeyState(VK_LWIN) | GetAsyncKeyState(VK_RWIN)) & 0x8000) != 0;
}

static LRESULT CALLBACK watch_pet_keys(int code, WPARAM message, LPARAM data) {
    if (code == HC_ACTION) {
        const auto *key = reinterpret_cast<const KBDLLHOOKSTRUCT *>(data);
        unsigned int vk = key->vkCode;
        bool down = message == WM_KEYDOWN || message == WM_SYSKEYDOWN;
        bool activity_allowed = typing_enabled && down && (!typing_focus_window || GetForegroundWindow() == typing_focus_window);
        if (activity_allowed && vk < 256) desk_key_pulses |= desk_keys[vk] | desk_keys[desk_key_alias(vk)];
        if (typing_enabled && vk < 256 && typing_key(vk)) {
            if (activity_allowed) {
                if (!typing_down[vk]) {
                    typing_down[vk] = true;
                    ++typing_held;
                }
                typing_flags |= 2;
            } else if (!down && typing_down[vk]) {
                typing_down[vk] = false;
                --typing_held;
                typing_flags |= 4;
            }
        }
        if (vk < 256 && tracked_keys[vk]) {
            if (down != tracked_down[vk]) {
                tracked_down[vk] = down;
                bool modified = shortcut_modifiers_down();
                unsigned int next = (key_write + 1) % 256;
                if (next == key_read) key_read = (key_read + 1) % 256;
                key_events[key_write] = {key->time, vk | (down ? 256u : 0u) | (modified ? 512u : 0u)};
                key_write = next;
            }
        }
    }
    return CallNextHookEx(pet_keys_hook, code, message, data);
}

static void stop_pet_keys() {
    if (pet_keys_hook) UnhookWindowsHookEx(pet_keys_hook);
    pet_keys_hook = nullptr;
    std::memset(tracked_keys, 0, sizeof(tracked_keys));
    std::memset(tracked_down, 0, sizeof(tracked_down));
    key_read = key_write = 0;
    typing_enabled = false;
    typing_focus_window = nullptr;
    std::memset(typing_down, 0, sizeof(typing_down));
    typing_held = typing_flags = 0;
    std::memset(desk_keys, 0, sizeof(desk_keys));
    desk_key_pulses = 0;
}

struct IconGroup {
    WORD id = 1;
    std::wstring name;
    std::vector<WORD> languages;
    bool named = false;
    LPCWSTR key() const { return named ? name.c_str() : MAKEINTRESOURCEW(id); }
};

static BOOL CALLBACK group_name(HMODULE, LPCWSTR, LPWSTR name, LONG_PTR data) {
    auto &group = *reinterpret_cast<IconGroup *>(data);
    if (IS_INTRESOURCE(name)) group.id = static_cast<WORD>(reinterpret_cast<ULONG_PTR>(name));
    else {
        group.name = name;
        group.named = true;
    }
    return FALSE;
}

static BOOL CALLBACK group_language(HMODULE, LPCWSTR, LPCWSTR, WORD language, LONG_PTR data) {
    reinterpret_cast<IconGroup *>(data)->languages.push_back(language);
    return TRUE;
}

template <typename T>
static T read_le(const BYTE *bytes) {
    T value;
    std::memcpy(&value, bytes, sizeof(value));
    return value;
}

static int64_t icon_error(DWORD code = ERROR_INVALID_DATA) {
    return -static_cast<int64_t>(code != ERROR_SUCCESS ? code : ERROR_INVALID_DATA);
}

static int64_t write_exe_icon(const wchar_t *exe, const wchar_t *ico) {
    HANDLE file = CreateFileW(ico, GENERIC_READ, FILE_SHARE_READ, nullptr, OPEN_EXISTING, 0, nullptr);
    if (file == INVALID_HANDLE_VALUE) return icon_error(GetLastError());
    DWORD size = GetFileSize(file, nullptr);
    if (size < 22 || size > 4 * 1024 * 1024) {
        CloseHandle(file);
        return icon_error();
    }
    std::vector<BYTE> input(size);
    DWORD read = 0;
    BOOL loaded = ReadFile(file, input.data(), size, &read, nullptr);
    CloseHandle(file);
    if (!loaded || read != size || read_le<WORD>(input.data()) != 0 || read_le<WORD>(input.data() + 2) != 1)
        return icon_error();
    WORD count = read_le<WORD>(input.data() + 4);
    DWORD header = 6 + 16 * count;
    if (count == 0 || count > 32 || header > size) return icon_error();
    for (int i = 0; i < count; ++i) {
        const BYTE *entry = input.data() + 6 + 16 * i;
        DWORD length = read_le<DWORD>(entry + 8), offset = read_le<DWORD>(entry + 12);
        if (length == 0 || offset < header || offset > size || length > size - offset) return icon_error();
    }
    IconGroup group;
    HMODULE image = LoadLibraryExW(exe, nullptr, LOAD_LIBRARY_AS_DATAFILE | LOAD_LIBRARY_AS_IMAGE_RESOURCE);
    if (!image) return icon_error(GetLastError());
    EnumResourceNamesW(image, MAKEINTRESOURCEW(14), group_name, reinterpret_cast<LONG_PTR>(&group));
    EnumResourceLanguagesW(image, MAKEINTRESOURCEW(14), group.key(), group_language, reinterpret_cast<LONG_PTR>(&group));
    FreeLibrary(image);
    if (group.languages.empty()) group.languages.push_back(MAKELANGID(LANG_NEUTRAL, SUBLANG_NEUTRAL));
    HANDLE update = BeginUpdateResourceW(exe, FALSE);
    if (!update) return icon_error(GetLastError());
    std::vector<BYTE> directory(6 + 14 * count);
    std::memcpy(directory.data(), input.data(), 6);
    bool ok = true;
    for (WORD language : group.languages) {
        for (WORD i = 0; i < count && ok; ++i) {
            BYTE *entry = input.data() + 6 + 16 * i;
            BYTE *record = directory.data() + 6 + 14 * i;
            WORD id = 60000 + i;
            std::memcpy(record, entry, 12);
            std::memcpy(record + 12, &id, 2);
            ok = UpdateResourceW(update, MAKEINTRESOURCEW(3), MAKEINTRESOURCEW(id), language,
                                 input.data() + read_le<DWORD>(entry + 12), read_le<DWORD>(entry + 8));
        }
        if (ok) ok = UpdateResourceW(update, MAKEINTRESOURCEW(14), group.key(), language,
                                    directory.data(), static_cast<DWORD>(directory.size()));
        if (!ok) break;
    }
    if (!ok) {
        DWORD error = GetLastError();
        EndUpdateResourceW(update, TRUE);
        return icon_error(error);
    }
    return EndUpdateResourceW(update, FALSE) ? 1 : icon_error(GetLastError());
}

static std::wstring native_path(GDExtensionConstStringPtr string) {
    auto length = string_chars(string, nullptr, 0);
    if (length <= 0 || length > 32760) return {};
    std::wstring result(static_cast<size_t>(length), L'\0');
    string_chars(string, reinterpret_cast<char16_t *>(result.data()), length);
    std::replace(result.begin(), result.end(), L'/', L'\\');
    return result;
}

static int64_t set_icon(GDExtensionConstStringPtr exe, GDExtensionConstStringPtr ico) {
    const auto executable = native_path(exe), icon = native_path(ico);
    return executable.empty() || icon.empty() ? icon_error(ERROR_INVALID_NAME) : write_exe_icon(executable.c_str(), icon.c_str());
}

static void icon_call(void *, GDExtensionClassInstancePtr, const GDExtensionConstVariantPtr *args,
                      GDExtensionInt count, GDExtensionVariantPtr result, GDExtensionCallError *error) {
    int64_t answer = 0;
    error->error = GDEXTENSION_CALL_OK;
    if (count != 2) {
        error->error = count < 2 ? GDEXTENSION_CALL_ERROR_TOO_FEW_ARGUMENTS : GDEXTENSION_CALL_ERROR_TOO_MANY_ARGUMENTS;
        error->expected = 2;
    } else if (variant_type(args[0]) != GDEXTENSION_VARIANT_TYPE_STRING ||
               variant_type(args[1]) != GDEXTENSION_VARIANT_TYPE_STRING) {
        error->error = GDEXTENSION_CALL_ERROR_INVALID_ARGUMENT;
        error->argument = variant_type(args[0]) == GDEXTENSION_VARIANT_TYPE_STRING ? 1 : 0;
        error->expected = GDEXTENSION_VARIANT_TYPE_STRING;
    } else {
        uint64_t paths[2] = {};
        read_string(&paths[0], const_cast<void *>(args[0]));
        read_string(&paths[1], const_cast<void *>(args[1]));
        answer = set_icon(&paths[0], &paths[1]);
        destroy_string(&paths[1]);
        destroy_string(&paths[0]);
    }
    write_int(result, &answer);
}

static void icon_ptrcall(void *, GDExtensionClassInstancePtr, const GDExtensionConstTypePtr *args,
                         GDExtensionTypePtr result) {
    *static_cast<int64_t *>(result) = set_icon(args[0], args[1]);
}

static LRESULT CALLBACK watch_menu_mouse(int code, WPARAM message, LPARAM data) {
    if (code == HC_ACTION && message == WM_LBUTTONDOWN) {
        RECT bounds;
        const auto *event = reinterpret_cast<const MSLLHOOKSTRUCT *>(data);
        if (GetWindowRect(watched_menu, &bounds) && !PtInRect(&bounds, event->pt))
            clicked_outside = true;
    }
    return CallNextHookEx(menu_mouse_hook, code, message, data);
}

static void stop_menu_watch() {
    if (menu_mouse_hook) UnhookWindowsHookEx(menu_mouse_hook);
    menu_mouse_hook = nullptr;
    watched_menu = nullptr;
    clicked_outside = false;
}

static LONG_PTR tool_window_style(LONG_PTR style) {
    return (style | WS_EX_TOOLWINDOW) & ~WS_EX_APPWINDOW;
}

struct PetSurface {
    HWND window = nullptr;
    HWND input = nullptr;
    HDC dc = nullptr;
    HBITMAP bitmap = nullptr;
    HGDIOBJ original = nullptr;
    BYTE *bgra = nullptr;
    SIZE size{};
    bool exit_focus_requested = false;

    ~PetSurface() {
        if (window) {
            SetWindowLongPtrW(window, GWLP_USERDATA, 0);
            DestroyWindow(window);
        }
        if (bitmap) {
            SelectObject(dc, original);
            DeleteObject(bitmap);
        }
        if (dc) DeleteDC(dc);
    }

    bool resize(LONG width, LONG height) {
        if (bitmap && size.cx == width && size.cy == height) return true;
        if (!dc) dc = CreateCompatibleDC(nullptr);
        if (!dc) return false;
        BITMAPINFO info{};
        info.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
        info.bmiHeader.biWidth = width;
        info.bmiHeader.biHeight = -height;
        info.bmiHeader.biPlanes = 1;
        info.bmiHeader.biBitCount = 32;
        info.bmiHeader.biCompression = BI_RGB;
        void *pixels = nullptr;
        HBITMAP next = CreateDIBSection(dc, &info, DIB_RGB_COLORS, &pixels, nullptr, 0);
        if (!next) return false;
        HGDIOBJ replaced = SelectObject(dc, next);
        if (!replaced || replaced == HGDI_ERROR) {
            DeleteObject(next);
            return false;
        }
        if (bitmap) DeleteObject(bitmap);
        else original = replaced;
        bitmap = next;
        bgra = static_cast<BYTE *>(pixels);
        size = {width, height};
        return true;
    }
};

static LRESULT CALLBACK layered_pet(HWND window, UINT message, WPARAM wparam, LPARAM lparam) {
    if (message == WM_NCCREATE) {
        auto *create = reinterpret_cast<const CREATESTRUCTW *>(lparam);
        SetWindowLongPtrW(window, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(create->lpCreateParams));
    }
    auto *surface = reinterpret_cast<PetSurface *>(GetWindowLongPtrW(window, GWLP_USERDATA));
    HWND input = surface ? surface->input : nullptr;
    if (message == WM_ERASEBKGND) return 1;
    if (message == WM_MOUSEACTIVATE && (GetWindowLongPtrW(window, GWL_EXSTYLE) & WS_EX_NOACTIVATE))
        return MA_NOACTIVATE;
    if (input && message == WM_SYSKEYDOWN && wparam == VK_F4 && (lparam & (1L << 29)))
        return SendMessageW(input, WM_CLOSE, 0, 0);
    if (surface && (message == WM_KEYDOWN || message == WM_KEYUP) && wparam == VK_ESCAPE) {
        if (message == WM_KEYDOWN) surface->exit_focus_requested = true;
        return 0;
    }
    if (input && (message == WM_CLOSE || message == WM_CHAR ||
                  message == WM_KEYDOWN || message == WM_KEYUP ||
                  message == WM_SYSKEYDOWN || message == WM_SYSKEYUP ||
                  (message >= WM_MOUSEFIRST && message <= WM_MOUSELAST))) {
        LRESULT result = SendMessageW(input, message, wparam, lparam);
        if ((message == WM_LBUTTONDOWN || message == WM_RBUTTONDOWN || message == WM_MBUTTONDOWN) &&
                GetCapture() == input) SetCapture(window);
        return result;
    }
    return DefWindowProcW(window, message, wparam, lparam);
}

static LRESULT CALLBACK own_pet_surface(HWND window, UINT message, WPARAM wparam, LPARAM lparam,
                                        UINT_PTR id, DWORD_PTR data) {
    if (message == WM_WINDOWPOSCHANGING) {
        auto *position = reinterpret_cast<WINDOWPOS *>(lparam);
        if (position->flags & SWP_SHOWWINDOW) {
            position->flags &= ~SWP_SHOWWINDOW;
            position->flags |= SWP_HIDEWINDOW;
        }
    } else if (message == WM_STYLECHANGING && static_cast<int>(wparam) == GWL_STYLE) {
        reinterpret_cast<STYLESTRUCT *>(lparam)->styleNew &= ~WS_VISIBLE;
    } else if (message == WM_NCDESTROY) {
        RemoveWindowSubclass(window, own_pet_surface, id);
        delete reinterpret_cast<PetSurface *>(data);
    }
    return DefSubclassProc(window, message, wparam, lparam);
}

static PetSurface *get_pet_surface(HWND window) {
    DWORD_PTR data = 0;
    return GetWindowSubclass(window, own_pet_surface, 1, &data) ? reinterpret_cast<PetSurface *>(data) : nullptr;
}

static bool set_layered_pet(HWND window, bool enabled) {
    auto *surface = get_pet_surface(window);
    if (enabled) {
        if (surface) return true;
        constexpr wchar_t name[] = L"RigPopLayeredPet";
        HINSTANCE module = GetModuleHandleW(nullptr);
        WNDCLASSW window_class{};
        window_class.lpfnWndProc = layered_pet;
        window_class.hInstance = module;
        window_class.hCursor = LoadCursor(nullptr, IDC_ARROW);
        window_class.lpszClassName = name;
        if (!RegisterClassW(&window_class) && GetLastError() != ERROR_CLASS_ALREADY_EXISTS) return false;
        wchar_t title[256]{};
        GetWindowTextW(window, title, 256);
        surface = new PetSurface();
        surface->input = window;
        surface->window = CreateWindowExW(WS_EX_LAYERED | WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE,
            name, title, WS_POPUP, 0, 0, 1, 1, nullptr, nullptr, module, surface);
        if (!surface->window || !SetWindowSubclass(window, own_pet_surface, 1, reinterpret_cast<DWORD_PTR>(surface))) {
            delete surface;
            return false;
        }
        ShowWindow(window, SW_HIDE);
        return true;
    }
    if (surface) {
        RemoveWindowSubclass(window, own_pet_surface, 1);
        delete surface;
    }
    return true;
}

static int64_t present_pet(int64_t handle, int64_t width, int64_t height, GDExtensionConstTypePtr bytes) {
    if (width < 1 || height < 1 || width > 16384 || height > 16384) return -ERROR_INVALID_PARAMETER;
    auto *surface = get_pet_surface(reinterpret_cast<HWND>(handle));
    if (!surface) return -ERROR_INVALID_WINDOW_HANDLE;
    int64_t length = 0;
    byte_array_size(const_cast<void *>(bytes), nullptr, &length, 0);
    if (length != width * height * 4) return -ERROR_INVALID_DATA;
    if (!surface->resize(static_cast<LONG>(width), static_cast<LONG>(height))) return -ERROR_NOT_ENOUGH_MEMORY;
    const BYTE *rgba = byte_array_index(bytes, 0);
    for (int64_t i = 0; i < length; i += 4) {
        const BYTE a = rgba[i + 3];
        // Godot has premultiplied the RGB channels while drawing to the transparent viewport.
        surface->bgra[i] = (std::min)(rgba[i + 2], a);
        surface->bgra[i + 1] = (std::min)(rgba[i + 1], a);
        surface->bgra[i + 2] = (std::min)(rgba[i], a);
        surface->bgra[i + 3] = a;
    }
    RECT current{};
    GetWindowRect(reinterpret_cast<HWND>(handle), &current);
    POINT position{current.left, current.top}, zero{};
    BLENDFUNCTION blend{AC_SRC_OVER, 0, 255, AC_SRC_ALPHA};
    if (UpdateLayeredWindow(surface->window, nullptr, &position, &surface->size,
                            surface->dc, &zero, 0, &blend, ULW_ALPHA)) return 1;
    return -static_cast<int64_t>(GetLastError());
}

static LRESULT CALLBACK keep_tool_window(HWND window, UINT message, WPARAM wparam, LPARAM lparam,
                                        UINT_PTR id, DWORD_PTR transparent) {
    if (message == WM_STYLECHANGING && static_cast<int>(wparam) == GWL_EXSTYLE) {
        // Godot recalculates the main window style from its flags on every focus-mode change.
        auto *styles = reinterpret_cast<STYLESTRUCT *>(lparam);
        styles->styleNew = static_cast<DWORD>(tool_window_style(styles->styleNew));
    } else if (message == WM_ERASEBKGND && transparent) {
        // The transparent render target supplies the entire client area.
        return 1;
    } else if (message == WM_NCDESTROY) {
        RemoveWindowSubclass(window, keep_tool_window, id);
    }
    return DefSubclassProc(window, message, wparam, lparam);
}

// Static-only interface: all handles must belong to this process.
static int64_t operate(int64_t handle, int64_t command, int64_t value) {
    HWND window = reinterpret_cast<HWND>(handle);
    DWORD process = 0;
    if (!IsWindow(window)) return 0;
    GetWindowThreadProcessId(window, &process);
    if (process != GetCurrentProcessId()) return 0;
    auto *surface = get_pet_surface(window);
    HWND displayed = surface ? surface->window : window;
    if (command == 0) {
        if (!SetWindowSubclass(window, keep_tool_window, 1, value != 0)) return 0;
        LONG_PTR style = GetWindowLongPtrW(window, GWL_EXSTYLE);
        LONG_PTR tool_style = tool_window_style(style);
        if (style != tool_style) {
            bool visible = IsWindowVisible(window);
            if (visible) ShowWindow(window, SW_HIDE);
            SetWindowLongPtrW(window, GWL_EXSTYLE, tool_style);
            SetWindowPos(window, nullptr, 0, 0, 0, 0,
                         SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE | SWP_FRAMECHANGED);
            if (visible) ShowWindow(window, SW_SHOWNOACTIVATE);
        }
        style = GetWindowLongPtrW(window, GWL_EXSTYLE);
        return style == tool_window_style(style);
    }
    if (command == 1) {
        ShowWindow(displayed, value ? SW_SHOWNOACTIVATE : SW_HIDE);
        return !!IsWindowVisible(displayed) == !!value;
    }
    if (command == 2) return GetWindowLongPtrW(displayed, GWL_EXSTYLE);
    if (command == 3) return !!IsWindowVisible(displayed);
    if (command == 4) {
        HWND foreground = GetForegroundWindow();
        DWORD owner = 0;
        GetWindowThreadProcessId(foreground, &owner);
        return owner != process ? reinterpret_cast<int64_t>(foreground) : 0;
    }
    if (command == 5) {
        SetForegroundWindow(displayed);
        if (surface && GetForegroundWindow() != displayed) {
            // The user selected Focus from a menu that deliberately did not activate the pet.
            DWORD foreground = GetWindowThreadProcessId(GetForegroundWindow(), nullptr);
            DWORD current = GetCurrentThreadId();
            if (foreground && foreground != current && AttachThreadInput(current, foreground, TRUE)) {
                SetForegroundWindow(displayed);
                AttachThreadInput(current, foreground, FALSE);
            }
        }
        return GetForegroundWindow() == displayed;
    }
    if (command == 6) {
        HWND foreground = GetForegroundWindow();
        DWORD owner = 0;
        GetWindowThreadProcessId(foreground, &owner);
        HWND previous = reinterpret_cast<HWND>(value);
        return owner == process && IsWindow(previous) && SetForegroundWindow(previous);
    }
    if (command == 7 && value > 0 && value < 256)
        return (GetAsyncKeyState(static_cast<int>(value)) & 0x8000) != 0;
    if (command == 8 && value >= 32 && value <= 0xffff) {
        SHORT key = VkKeyScanW(static_cast<WCHAR>(value));
        return key == -1 ? 0 : LOBYTE(key);
    }
    if (command == 9) {
        stop_menu_watch();
        if (!value) return 1;
        HWND menu = reinterpret_cast<HWND>(value);
        DWORD menu_process = 0;
        GetWindowThreadProcessId(menu, &menu_process);
        if (menu_process != process) return 0;
        HMODULE module = nullptr;
        GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                          reinterpret_cast<LPCWSTR>(&watch_menu_mouse), &module);
        watched_menu = menu;
        menu_mouse_hook = SetWindowsHookExW(WH_MOUSE_LL, watch_menu_mouse, module, 0);
        return menu_mouse_hook != nullptr;
    }
    if (command == 10) return clicked_outside;
    if (command == 11) {
        stop_pet_keys();
        if (!value) return 1;
        HMODULE module = nullptr;
        GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                          reinterpret_cast<LPCWSTR>(&watch_pet_keys), &module);
        pet_keys_hook = SetWindowsHookExW(WH_KEYBOARD_LL, watch_pet_keys, module, 0);
        typing_enabled = pet_keys_hook && (value & 2);
        typing_focus_window = (value & 4) ? displayed : nullptr;
        return pet_keys_hook != nullptr;
    }
    if (command == 12 && value > 0 && value < 256 && pet_keys_hook) {
        tracked_keys[value] = true;
        tracked_down[value] = (GetAsyncKeyState(static_cast<int>(value)) & 0x8000) != 0;
        return 1;
    }
    if (command == 13 && key_read != key_write) {
        auto event = key_events[key_read];
        key_read = (key_read + 1) % 256;
        return (static_cast<int64_t>(GetTickCount() - event.time) << 10) | event.code;
    }
    if (command == 14) return set_layered_pet(window, value != 0);
    if (command == 15 && surface) {
        LONG_PTR style = GetWindowLongPtrW(displayed, GWL_EXSTYLE) & ~(WS_EX_TRANSPARENT | WS_EX_NOACTIVATE);
        if (value == 2) style |= WS_EX_TRANSPARENT;
        if (value != 1) style |= WS_EX_NOACTIVATE;
        SetWindowLongPtrW(displayed, GWL_EXSTYLE, style);
        return 1;
    }
    if (command == 16)
        return SetWindowPos(displayed, value ? HWND_TOPMOST : HWND_NOTOPMOST, 0, 0, 0, 0,
                            SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
    if (command == 17 && surface) return GetForegroundWindow() == displayed;
    if (command == 18 && surface) {
        bool requested = surface->exit_focus_requested;
        surface->exit_focus_requested = false;
        return requested;
    }
    if (command == 19) {
        // Reconcile held keys after a release missed during a desktop or focus switch.
        for (unsigned int key = 0; typing_held && key < 256; ++key) {
            if (typing_down[key] && !(GetAsyncKeyState(static_cast<int>(key)) & 0x8000)) {
                typing_down[key] = false;
                --typing_held;
                typing_flags |= 4;
            }
        }
        unsigned int activity = typing_flags | (typing_held ? 1u : 0u);
        typing_flags = 0;
        return activity;
    }
    if (command == 20 && value > 0 && (value >> 8) < 24) {
        desk_keys[value & 255] |= 1u << (value >> 8);
        return 1;
    }
    if (command == 21) {
        uint32_t pulses = desk_key_pulses;
        desk_key_pulses = 0;
        uint32_t held = 0;
        if (!typing_focus_window || GetForegroundWindow() == typing_focus_window) {
            for (unsigned int key = 1; key < 256; ++key)
                if (desk_keys[key] && (GetAsyncKeyState(static_cast<int>(key)) & 0x8000)) held |= desk_keys[key];
        }
        return static_cast<int64_t>(pulses) | (static_cast<int64_t>(held) << 24);
    }
    return 0;
}

static void call(void *, GDExtensionClassInstancePtr, const GDExtensionConstVariantPtr *args,
                 GDExtensionInt count, GDExtensionVariantPtr result, GDExtensionCallError *error) {
    int64_t values[3] = {};
    error->error = GDEXTENSION_CALL_OK;
    if (count != 3) {
        error->error = count < 3 ? GDEXTENSION_CALL_ERROR_TOO_FEW_ARGUMENTS : GDEXTENSION_CALL_ERROR_TOO_MANY_ARGUMENTS;
        error->expected = 3;
    } else {
        for (int i = 0; i < 3; ++i) {
            if (variant_type(args[i]) != GDEXTENSION_VARIANT_TYPE_INT) {
                error->error = GDEXTENSION_CALL_ERROR_INVALID_ARGUMENT;
                error->argument = i;
                error->expected = GDEXTENSION_VARIANT_TYPE_INT;
                break;
            }
            read_int(&values[i], const_cast<void *>(args[i]));
        }
    }
    int64_t answer = error->error == GDEXTENSION_CALL_OK ? operate(values[0], values[1], values[2]) : 0;
    write_int(result, &answer);
}

static void ptrcall(void *, GDExtensionClassInstancePtr, const GDExtensionConstTypePtr *args, GDExtensionTypePtr result) {
    *static_cast<int64_t *>(result) = operate(*static_cast<const int64_t *>(args[0]),
                                            *static_cast<const int64_t *>(args[1]),
                                            *static_cast<const int64_t *>(args[2]));
}

static void free_instance(void *, GDExtensionClassInstancePtr) {}

static void present_call(void *, GDExtensionClassInstancePtr, const GDExtensionConstVariantPtr *args,
                         GDExtensionInt count, GDExtensionVariantPtr result, GDExtensionCallError *error) {
    int64_t answer = -ERROR_INVALID_PARAMETER;
    error->error = GDEXTENSION_CALL_OK;
    if (count != 4) {
        error->error = count < 4 ? GDEXTENSION_CALL_ERROR_TOO_FEW_ARGUMENTS : GDEXTENSION_CALL_ERROR_TOO_MANY_ARGUMENTS;
        error->expected = 4;
    } else {
        for (int i = 0; i < 4; ++i) {
            auto expected = i < 3 ? GDEXTENSION_VARIANT_TYPE_INT : GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY;
            if (variant_type(args[i]) != expected) {
                error->error = GDEXTENSION_CALL_ERROR_INVALID_ARGUMENT;
                error->argument = i;
                error->expected = expected;
                break;
            }
        }
        if (error->error == GDEXTENSION_CALL_OK) {
            int64_t values[3]{};
            for (int i = 0; i < 3; ++i) read_int(&values[i], const_cast<void *>(args[i]));
            uint64_t data[2]{}; // PackedByteArray on the supported 64-bit Godot build.
            read_bytes(data, const_cast<void *>(args[3]));
            answer = present_pet(values[0], values[1], values[2], data);
            destroy_bytes(data);
        }
    }
    write_int(result, &answer);
}

static void present_ptrcall(void *, GDExtensionClassInstancePtr, const GDExtensionConstTypePtr *args, GDExtensionTypePtr result) {
    *static_cast<int64_t *>(result) = present_pet(*static_cast<const int64_t *>(args[0]),
        *static_cast<const int64_t *>(args[1]), *static_cast<const int64_t *>(args[2]), args[3]);
}

static void initialize(void *, GDExtensionInitializationLevel level) {
    if (level != GDEXTENSION_INITIALIZATION_SCENE) return;
    auto name_new = reinterpret_cast<GDExtensionInterfaceStringNameNewWithUtf8Chars>(api("string_name_new_with_utf8_chars"));
    auto destructor = reinterpret_cast<GDExtensionInterfaceVariantGetPtrDestructor>(api("variant_get_ptr_destructor"))(GDEXTENSION_VARIANT_TYPE_STRING_NAME);
    auto register_class = reinterpret_cast<GDExtensionInterfaceClassdbRegisterExtensionClass4>(api("classdb_register_extension_class4"));
    auto register_method = reinterpret_cast<GDExtensionInterfaceClassdbRegisterExtensionClassMethod>(api("classdb_register_extension_class_method"));
    uint64_t names[7] = {};
    uint64_t empty_string = 0;
    reinterpret_cast<GDExtensionInterfaceStringNewWithUtf8Chars>(api("string_new_with_utf8_chars"))(&empty_string, "");
    const char *texts[] = {"RigPopWindows", "RefCounted", "operate", "handle", "command", "value", ""};
    for (int i = 0; i < 7; ++i) name_new(&names[i], texts[i]);
    GDExtensionClassCreationInfo4 info = {};
    info.is_abstract = true;
    info.is_exposed = true;
    info.is_runtime = true;
    info.free_instance_func = free_instance;
    register_class(library, &names[0], &names[1], &info);
    GDExtensionPropertyInfo arguments[4] = {};
    GDExtensionClassMethodArgumentMetadata metadata[4] = {};
    for (int i = 0; i < 4; ++i) {
        arguments[i].type = GDEXTENSION_VARIANT_TYPE_INT;
        arguments[i].name = &names[3 + i];
        arguments[i].class_name = &names[6];
        arguments[i].hint_string = &empty_string;
        arguments[i].usage = 6;
    }
    GDExtensionPropertyInfo returns = {};
    returns.type = GDEXTENSION_VARIANT_TYPE_INT;
    returns.name = &names[6];
    returns.class_name = &names[6];
    returns.hint_string = &empty_string;
    returns.usage = 6;
    GDExtensionClassMethodInfo method = {};
    method.name = &names[2];
    method.call_func = call;
    method.ptrcall_func = ptrcall;
    method.method_flags = GDEXTENSION_METHOD_FLAG_NORMAL | GDEXTENSION_METHOD_FLAG_STATIC;
    method.has_return_value = true;
    method.return_value_info = &returns;
    method.argument_count = 3;
    method.arguments_info = arguments;
    method.arguments_metadata = metadata;
    register_method(library, &names[0], &method);
    uint64_t surface_names[5]{};
    const char *surface_texts[] = {"present_pet", "width", "height", "pixels", "size"};
    for (int i = 0; i < 5; ++i) name_new(&surface_names[i], surface_texts[i]);
    byte_array_size = reinterpret_cast<GDExtensionInterfaceVariantGetPtrBuiltinMethod>(api("variant_get_ptr_builtin_method"))(
        GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY, &surface_names[4], 3173160232);
    arguments[0].type = GDEXTENSION_VARIANT_TYPE_INT;
    arguments[0].name = &names[3];
    for (int i = 1; i < 4; ++i) arguments[i].name = &surface_names[i];
    arguments[3].type = GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY;
    method.name = &surface_names[0];
    method.call_func = present_call;
    method.ptrcall_func = present_ptrcall;
    method.argument_count = 4;
    if (byte_array_size) register_method(library, &names[0], &method);
    for (uint64_t &name : surface_names) destructor(&name);
    uint64_t icon_names[3] = {};
    name_new(&icon_names[0], "set_executable_icon");
    name_new(&icon_names[1], "executable");
    name_new(&icon_names[2], "icon");
    for (int i = 0; i < 2; ++i) {
        arguments[i].type = GDEXTENSION_VARIANT_TYPE_STRING;
        arguments[i].name = &icon_names[i + 1];
    }
    method.name = &icon_names[0];
    method.call_func = icon_call;
    method.ptrcall_func = icon_ptrcall;
    method.argument_count = 2;
    register_method(library, &names[0], &method);
    for (uint64_t &name : icon_names) destructor(&name);
    for (int i = 0; i < 7; ++i) destructor(&names[i]);
    reinterpret_cast<GDExtensionInterfaceVariantGetPtrDestructor>(api("variant_get_ptr_destructor"))(GDEXTENSION_VARIANT_TYPE_STRING)(&empty_string);
}

static void deinitialize(void *, GDExtensionInitializationLevel level) {
    if (level != GDEXTENSION_INITIALIZATION_SCENE) return;
    stop_menu_watch();
    stop_pet_keys();
    uint64_t name = 0;
    reinterpret_cast<GDExtensionInterfaceStringNameNewWithUtf8Chars>(api("string_name_new_with_utf8_chars"))(&name, "RigPopWindows");
    reinterpret_cast<GDExtensionInterfaceClassdbUnregisterExtensionClass>(api("classdb_unregister_extension_class"))(library, &name);
    reinterpret_cast<GDExtensionInterfaceVariantGetPtrDestructor>(api("variant_get_ptr_destructor"))(GDEXTENSION_VARIANT_TYPE_STRING_NAME)(&name);
}

extern "C" __declspec(dllexport) GDExtensionBool rigpop_windows_init(
    GDExtensionInterfaceGetProcAddress get_proc, GDExtensionClassLibraryPtr supplied_library,
    GDExtensionInitialization *initialization) {
    api = get_proc;
    library = supplied_library;
    variant_type = reinterpret_cast<GDExtensionInterfaceVariantGetType>(api("variant_get_type"));
    read_int = reinterpret_cast<GDExtensionInterfaceGetVariantToTypeConstructor>(api("get_variant_to_type_constructor"))(GDEXTENSION_VARIANT_TYPE_INT);
    read_string = reinterpret_cast<GDExtensionInterfaceGetVariantToTypeConstructor>(api("get_variant_to_type_constructor"))(GDEXTENSION_VARIANT_TYPE_STRING);
    string_chars = reinterpret_cast<GDExtensionInterfaceStringToUtf16Chars>(api("string_to_utf16_chars"));
    destroy_string = reinterpret_cast<GDExtensionInterfaceVariantGetPtrDestructor>(api("variant_get_ptr_destructor"))(GDEXTENSION_VARIANT_TYPE_STRING);
    read_bytes = reinterpret_cast<GDExtensionInterfaceGetVariantToTypeConstructor>(api("get_variant_to_type_constructor"))(GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY);
    destroy_bytes = reinterpret_cast<GDExtensionInterfaceVariantGetPtrDestructor>(api("variant_get_ptr_destructor"))(GDEXTENSION_VARIANT_TYPE_PACKED_BYTE_ARRAY);
    byte_array_index = reinterpret_cast<GDExtensionInterfacePackedByteArrayOperatorIndexConst>(api("packed_byte_array_operator_index_const"));
    write_int = reinterpret_cast<GDExtensionInterfaceGetVariantFromTypeConstructor>(api("get_variant_from_type_constructor"))(GDEXTENSION_VARIANT_TYPE_INT);
    initialization->minimum_initialization_level = GDEXTENSION_INITIALIZATION_SCENE;
    initialization->initialize = initialize;
    initialization->deinitialize = deinitialize;
    return true;
}
