// AetherCanvas AI as a Windows program: this exe is the window (WebView2, Microsoft Edge's engine); the backend stays
// Python. It starts ComfyUI (unless it already answers) and app.py, hidden, in a job object so closing the window
// stops what it started; it makes the Python environment first if there isn't one (as run.bat does); while it all
// starts, a loading screen says what's happening; then the window shows http://127.0.0.1:7870.
//   AetherCanvas.exe [--dev]   (--dev: the page's DevTools)
// Settings as run.bat / start_comfy.bat: COMFYUI_DIR, COMFYUI_ARGS, COMFY_SERVER (environment variables).
#define NOMINMAX
#include <winsock2.h>
#include <ws2tcpip.h>
#include <windows.h>
#include <shlobj.h>
#include <shellapi.h>
#include <wrl.h>

#include <atomic>
#include <string>
#include <thread>

#include "WebView2.h"
#include "WebView2EnvironmentOptions.h"

using Microsoft::WRL::Callback;
using Microsoft::WRL::ComPtr;

static HWND window;
static ComPtr<ICoreWebView2Controller> controller;
static ComPtr<ICoreWebView2> web;
static std::wstring appDir;
static bool dev = false;
static HANDLE job = nullptr;
static const int PORT = 7870;
static const UINT WM_STATUS = WM_APP + 1, WM_READY = WM_APP + 2, WM_FAILED = WM_APP + 3;
static std::wstring statusText = L"Starting";

static bool exists(const std::wstring& p) { return GetFileAttributesW(p.c_str()) != INVALID_FILE_ATTRIBUTES; }
static std::wstring env(const wchar_t* name, const std::wstring& def) {
    wchar_t b[2048]; const DWORD n = GetEnvironmentVariableW(name, b, 2048);
    return n > 0 && n < 2048 ? std::wstring(b, n) : def;
}
static void status(const std::wstring& s) { statusText = s; PostMessageW(window, WM_STATUS, 0, 0); }

// something listening on 127.0.0.1:port (the server's up)
static bool answers(int port) {
    SOCKET s = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
    if (s == INVALID_SOCKET) return false;
    sockaddr_in a{}; a.sin_family = AF_INET; a.sin_port = htons((u_short)port); inet_pton(AF_INET, "127.0.0.1", &a.sin_addr);
    const bool ok = connect(s, (sockaddr*)&a, sizeof a) == 0;
    closesocket(s);
    return ok;
}
// a program, hidden, its output into a log; in the job (it ends with the window) unless detached
static HANDLE run(const std::wstring& cmd, const std::wstring& dir, const std::wstring& log, bool inJob = true) {
    SECURITY_ATTRIBUTES sa{sizeof sa, nullptr, TRUE};
    HANDLE out = CreateFileW(log.c_str(), FILE_APPEND_DATA, FILE_SHARE_READ | FILE_SHARE_WRITE, &sa, OPEN_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
    STARTUPINFOW si{}; si.cb = sizeof si; si.dwFlags = STARTF_USESTDHANDLES | STARTF_USESHOWWINDOW; si.wShowWindow = SW_HIDE;
    si.hStdOutput = out; si.hStdError = out; si.hStdInput = GetStdHandle(STD_INPUT_HANDLE);
    PROCESS_INFORMATION pi{};
    std::wstring c = cmd;
    const BOOL ok = CreateProcessW(nullptr, c.data(), nullptr, nullptr, TRUE, CREATE_NO_WINDOW | CREATE_SUSPENDED, nullptr, dir.c_str(), &si, &pi);
    if (out != INVALID_HANDLE_VALUE) CloseHandle(out);
    if (!ok) return nullptr;
    if (inJob && job) AssignProcessToJobObject(job, pi.hProcess);
    ResumeThread(pi.hThread); CloseHandle(pi.hThread);
    return pi.hProcess;
}
static DWORD waitFor(HANDLE p) { DWORD code = 1; if (p) { WaitForSingleObject(p, INFINITE); GetExitCodeProcess(p, &code); CloseHandle(p); } return code; }

// the start, on its own thread: the environment, ComfyUI, the app
static void backend() {
    const std::wstring venvPy = appDir + L"\\venv\\Scripts\\python.exe", log = appDir + L"\\shell.log";
    if (!exists(venvPy)) {   // as run.bat: the virtual environment and the requirements, once
        status(L"Making the Python environment (once: a few minutes)");
        if (waitFor(run(L"python -m venv venv", appDir, log)) != 0 || !exists(venvPy)) { status(L"Couldn't make the Python environment: is Python installed? (shell.log)"); PostMessageW(window, WM_FAILED, 0, 0); return; }
        status(L"Installing what AetherCanvas needs (once)");
        if (waitFor(run(L"\"" + venvPy + L"\" -m pip install -r requirements.txt", appDir, log)) != 0) { status(L"Installing failed (see shell.log)"); PostMessageW(window, WM_FAILED, 0, 0); return; }
    }
    // ComfyUI: on this PC, unless it already answers (or COMFY_SERVER points at another machine)
    const std::wstring server = env(L"COMFY_SERVER", L"http://127.0.0.1:8188");
    const bool local = server.find(L"127.0.0.1") != std::wstring::npos || server.find(L"localhost") != std::wstring::npos;
    int comfyPort = 8188; { const size_t c = server.rfind(L':'); if (c != std::wstring::npos) comfyPort = _wtoi(server.c_str() + c + 1); if (comfyPort <= 0) comfyPort = 8188; }
    if (local && !answers(comfyPort)) {
        const std::wstring dir = env(L"COMFYUI_DIR", L"C:\\cc\\ComfyUI");
        if (exists(dir + L"\\main.py")) {
            status(L"Starting ComfyUI");
            const std::wstring py = exists(dir + L"\\venv\\Scripts\\python.exe") ? L"\"" + dir + L"\\venv\\Scripts\\python.exe\"" : L"python";
            const std::wstring args = env(L"COMFYUI_ARGS", L"--disable-comfy-compiler --disable-dynamic-vram --disable-async-offload --cache-ram 6 16");
            HANDLE h = run(py + L" main.py " + args, dir, appDir + L"\\comfy.log"); if (h) CloseHandle(h);
            for (int i = 0; i < 180 && !answers(comfyPort); ++i) {
                status(L"Starting ComfyUI (" + std::to_wstring(i) + L" s)");
                Sleep(1000);
            }
            if (!answers(comfyPort)) status(L"ComfyUI didn't answer (comfy.log): AetherCanvas starts anyway");
        } else status(L"ComfyUI isn't in " + dir + L" (set COMFYUI_DIR): AetherCanvas starts anyway");
    }
    // the app
    if (!answers(PORT)) {
        status(L"Starting AetherCanvas");
        HANDLE h = run(L"\"" + venvPy + L"\" app.py", appDir, appDir + L"\\server.log"); if (h) CloseHandle(h);
        for (int i = 0; i < 120 && !answers(PORT); ++i) Sleep(500);
    }
    if (answers(PORT)) PostMessageW(window, WM_READY, 0, 0);
    else { status(L"AetherCanvas didn't start (server.log)"); PostMessageW(window, WM_FAILED, 0, 0); }
}

// the loading screen: the Atelier look (greys, the Atelier blue), the name, what's happening
static const wchar_t* LOADING = LR"HTML(<!DOCTYPE html><html><head><meta charset="utf-8"><style>
html,body{margin:0;height:100%;background:#1a1a1a;color:#e6e6e6;font-family:"Segoe UI",Arial,sans-serif;overflow:hidden}
.box{position:absolute;left:60px;top:50%;transform:translateY(-50%)}
h1{font-weight:300;font-size:54px;margin:0}h1 b{font-weight:300;color:#007bb7}
.v{color:#9a9a9a;margin:10px 0 0 2px}.s{position:fixed;left:60px;bottom:40px;color:#e6e6e6}
.c{position:fixed;left:60px;bottom:16px;color:#9a9a9a;font-size:12px}
.bar{position:fixed;left:0;right:0;bottom:0;height:3px;background:#333}.bar i{display:block;height:100%;width:30%;background:#007bb7;animation:m 1.6s infinite ease-in-out}
@keyframes m{0%{margin-left:-30%}100%{margin-left:100%}}
</style></head><body><div class="box"><h1>AetherCanvas <b>AI</b></h1><div class="v">Pictures and video from words, on your own PC</div></div>
<div class="s" id="s">Starting</div><div class="c">Farica&#9734;Kimora &copy; Cursed Entertainment &middot; ComfyUI and Python inside</div><div class="bar"><i></i></div>
<script>function setStatus(t){document.getElementById('s').textContent=t}</script></body></html>)HTML";

static std::wstring jsString(const std::wstring& s) {
    std::wstring o = L"'";
    for (wchar_t c : s) { if (c == L'\'' || c == L'\\') o += L'\\'; o += c; }
    return o + L"'";
}
static void fit() { if (!controller) return; RECT r; GetClientRect(window, &r); controller->put_Bounds(r); }
static void startWebView() {
    wchar_t p[MAX_PATH]; SHGetFolderPathW(nullptr, CSIDL_LOCAL_APPDATA, nullptr, 0, p);
    const std::wstring data = std::wstring(p) + L"\\AetherCanvas"; CreateDirectoryW(data.c_str(), nullptr);
    auto options = Microsoft::WRL::Make<CoreWebView2EnvironmentOptions>();
    const HRESULT started = CreateCoreWebView2EnvironmentWithOptions(nullptr, data.c_str(), options.Get(),
        Callback<ICoreWebView2CreateCoreWebView2EnvironmentCompletedHandler>(
            [](HRESULT result, ICoreWebView2Environment* e) -> HRESULT {
                if (FAILED(result)) { MessageBoxW(window, L"Windows' WebView2 runtime didn't start.", L"AetherCanvas AI", MB_ICONERROR); return result; }
                return e->CreateCoreWebView2Controller(window, Callback<ICoreWebView2CreateCoreWebView2ControllerCompletedHandler>(
                    [](HRESULT made, ICoreWebView2Controller* created) -> HRESULT {
                        if (FAILED(made)) return made;
                        controller = created; controller->get_CoreWebView2(&web);
                        ComPtr<ICoreWebView2Controller2> c2; if (SUCCEEDED(controller.As(&c2))) c2->put_DefaultBackgroundColor({255, 26, 26, 26});
                        ComPtr<ICoreWebView2Settings> st;
                        if (SUCCEEDED(web->get_Settings(&st))) { st->put_AreDevToolsEnabled(dev); st->put_IsStatusBarEnabled(FALSE); }
                        // the app's title is the window's; links out open in the real browser; downloads as Edge does them
                        web->add_DocumentTitleChanged(Callback<ICoreWebView2DocumentTitleChangedEventHandler>(
                            [](ICoreWebView2* s, IUnknown*) -> HRESULT { LPWSTR t = nullptr; if (SUCCEEDED(s->get_DocumentTitle(&t)) && t) { if (*t && wcsncmp(t, L"127.0.0.1", 9) && wcsncmp(t, L"data:", 5)) SetWindowTextW(window, t); CoTaskMemFree(t); } return S_OK; }).Get(), nullptr);
                        web->add_NewWindowRequested(Callback<ICoreWebView2NewWindowRequestedEventHandler>(
                            [](ICoreWebView2*, ICoreWebView2NewWindowRequestedEventArgs* a) -> HRESULT { LPWSTR u = nullptr; a->get_Uri(&u); if (u) { ShellExecuteW(nullptr, L"open", u, nullptr, nullptr, SW_SHOWNORMAL); CoTaskMemFree(u); } a->put_Handled(TRUE); return S_OK; }).Get(), nullptr);
                        web->add_PermissionRequested(Callback<ICoreWebView2PermissionRequestedEventHandler>(   // the phone QR's camera page, the clipboard
                            [](ICoreWebView2*, ICoreWebView2PermissionRequestedEventArgs* a) -> HRESULT { COREWEBVIEW2_PERMISSION_KIND k; a->get_PermissionKind(&k);
                                if (k == COREWEBVIEW2_PERMISSION_KIND_CLIPBOARD_READ || k == COREWEBVIEW2_PERMISSION_KIND_MICROPHONE || k == COREWEBVIEW2_PERMISSION_KIND_CAMERA) a->put_State(COREWEBVIEW2_PERMISSION_STATE_ALLOW); return S_OK; }).Get(), nullptr);
                        fit();
                        web->NavigateToString(LOADING);
                        std::thread(backend).detach();
                        return S_OK;
                    }).Get());
            }).Get());
    if (FAILED(started)) { MessageBoxW(window, L"AetherCanvas needs Microsoft's WebView2 runtime (part of Windows 11; for Windows 10: microsoft.com/edge/webview2).", L"AetherCanvas AI", MB_ICONERROR); PostQuitMessage(1); }
}
static LRESULT CALLBACK windowProc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
    switch (msg) {
    case WM_SIZE: fit(); return 0;
    case WM_SETFOCUS: if (controller) controller->MoveFocus(COREWEBVIEW2_MOVE_FOCUS_REASON_PROGRAMMATIC); return 0;
    case WM_STATUS: if (web) web->ExecuteScript((L"setStatus(" + jsString(statusText) + L")").c_str(), nullptr); return 0;
    case WM_READY: if (web) web->Navigate((L"http://127.0.0.1:" + std::to_wstring(PORT) + L"/").c_str()); return 0;
    case WM_FAILED: return 0;   // the loading screen says what went wrong
    case WM_DESTROY: PostQuitMessage(0); return 0;
    }
    return DefWindowProcW(hwnd, msg, wp, lp);
}

int WINAPI wWinMain(HINSTANCE instance, HINSTANCE, PWSTR, int show) {
    CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);
    SetProcessDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
    WSADATA wsa; WSAStartup(MAKEWORD(2, 2), &wsa);
    wchar_t exe[MAX_PATH]; GetModuleFileNameW(nullptr, exe, MAX_PATH);
    appDir = exe; appDir = appDir.substr(0, appDir.find_last_of(L'\\'));
    if (!exists(appDir + L"\\app.py") && exists(appDir + L"\\..\\app.py")) appDir += L"\\..";   // (run from shell\ while building)
    { wchar_t f[MAX_PATH * 2]; GetFullPathNameW(appDir.c_str(), MAX_PATH * 2, f, nullptr); appDir = f; }
    int argc = 0; LPWSTR* argv = CommandLineToArgvW(GetCommandLineW(), &argc);
    for (int i = 1; i < argc; ++i) if (!wcscmp(argv[i], L"--dev")) dev = true;
    LocalFree(argv);
    if (!exists(appDir + L"\\app.py")) { MessageBoxW(nullptr, (L"AetherCanvas's files aren't here:\n" + appDir + L"\n\nKeep this program beside app.py.").c_str(), L"AetherCanvas AI", MB_ICONERROR); return 1; }
    // what this starts ends with it (closing the window stops ComfyUI and the app it started)
    job = CreateJobObjectW(nullptr, nullptr);
    JOBOBJECT_EXTENDED_LIMIT_INFORMATION li{}; li.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
    SetInformationJobObject(job, JobObjectExtendedLimitInformation, &li, sizeof li);

    WNDCLASSW wc = {};
    wc.lpfnWndProc = windowProc; wc.hInstance = instance;
    wc.hIcon = LoadIconW(instance, MAKEINTRESOURCEW(1)); wc.hCursor = LoadCursor(nullptr, IDC_ARROW);
    wc.hbrBackground = CreateSolidBrush(RGB(26, 26, 26)); wc.lpszClassName = L"AetherCanvas";
    RegisterClassW(&wc);
    window = CreateWindowW(wc.lpszClassName, L"AetherCanvas AI", WS_OVERLAPPEDWINDOW, CW_USEDEFAULT, CW_USEDEFAULT, 1500, 950, nullptr, nullptr, instance, nullptr);
    ShowWindow(window, show == SW_SHOWDEFAULT || show == SW_SHOWNORMAL ? SW_MAXIMIZE : show);
    startWebView();
    MSG m;
    while (GetMessageW(&m, nullptr, 0, 0)) { TranslateMessage(&m); DispatchMessageW(&m); }
    if (job) CloseHandle(job);   // the job's processes end here
    return 0;
}
