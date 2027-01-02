// FigDrop cho Windows. Một file exe, không cần cài thêm gì.
#include "glass.h"
#include "links.h"
#include "version.h"
#include <dwmapi.h>
#include <ole2.h>
#include <shellapi.h>
#include <shlobj.h>
#include <tlhelp32.h>
#include <uiautomation.h>
#include <windowsx.h>
#include <winhttp.h>
#include <bcrypt.h>
#include <map>
using std::string; using std::wstring; using std::vector;

static const wchar_t* CLS = L"FigDropWindow"; static const wchar_t* SETTINGS = L"Software\\FigDrop"; static const wchar_t* PROGID = L"FigDropURL";
static const wchar_t* CLIENT = L"Software\\Clients\\StartMenuInternet\\FigDrop"; static const wchar_t* RUNKEY = L"Software\\Microsoft\\Windows\\CurrentVersion\\Run";
enum { WM_TRAY = WM_APP + 1, WM_TAB, WM_UPDATE, WM_GOT, WM_SHORT, T_IDLE = 1 };

// ---------- tiện ích ----------
static wstring wide(const string& s) { int n = MultiByteToWideChar(CP_UTF8, 0, s.data(), (int)s.size(), 0, 0); wstring w(n, 0); MultiByteToWideChar(CP_UTF8, 0, s.data(), (int)s.size(), &w[0], n); return w; }
static string utf8(const wstring& w) { int n = WideCharToMultiByte(CP_UTF8, 0, w.data(), (int)w.size(), 0, 0, 0, 0); string s(n, 0); WideCharToMultiByte(CP_UTF8, 0, w.data(), (int)w.size(), &s[0], n, 0, 0); return s; }
static wstring regGet(HKEY root, const wstring& key, const wchar_t* name) { wchar_t b[2048]; DWORD n = sizeof b; return RegGetValueW(root, key.c_str(), name, RRF_RT_REG_SZ, 0, b, &n) ? L"" : b; }
static void regSet(const wstring& key, const wchar_t* name, const wstring& v) { RegSetKeyValueW(HKEY_CURRENT_USER, key.c_str(), name, REG_SZ, v.c_str(), (DWORD)(v.size() + 1) * 2); }
static bool flag(const wchar_t* n, bool def) { DWORD v, s = 4; return RegGetValueW(HKEY_CURRENT_USER, SETTINGS, n, RRF_RT_REG_DWORD, 0, &v, &s) ? def : v != 0; }
static void setFlag(const wchar_t* n, bool on) { DWORD v = on; RegSetKeyValueW(HKEY_CURRENT_USER, SETTINGS, n, REG_DWORD, &v, 4); }
static wstring exePath() { wchar_t b[MAX_PATH * 2]; GetModuleFileNameW(0, b, MAX_PATH * 2); return b; }
static wstring homeExe() { PWSTR p; if (SHGetKnownFolderPath(FOLDERID_LocalAppData, 0, 0, &p)) return exePath(); wstring s = p; CoTaskMemFree(p); return s + L"\\FigDrop\\FigDrop.exe"; }
static wstring processName(DWORD pid) { HANDLE h = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, 0, pid); if (!h) return L""; wchar_t b[1024]; DWORD n = 1024; BOOL ok = QueryFullProcessImageNameW(h, 0, b, &n); CloseHandle(h); if (!ok) return L""; wstring s = b; s = s.substr(s.find_last_of(L'\\') + 1); for (auto& c : s) c = towlower(c); return s; }
static DWORD parentPid() { DWORD me = GetCurrentProcessId(), r = 0; HANDLE h = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0); PROCESSENTRY32W e{ sizeof e }; for (BOOL b = Process32FirstW(h, &e); b; b = Process32NextW(h, &e)) if (e.th32ProcessID == me) r = e.th32ParentProcessID; CloseHandle(h); return r; }

// ---------- cập nhật ----------
#ifndef API_URL
#define API_URL "https://api.github.com/repos/" REPO "/releases/latest"
#define FILE_URL "https://github.com/" REPO "/releases/download/"
#endif
struct Release { string version, file, sha; bool ok = false, manual = false; };
static bool newerThan(const string& a, const string& b) { auto x = split(a, '.'), y = split(b, '.'); for (size_t i = 0; i < std::max(x.size(), y.size()); i++) { int p = i < x.size() ? atoi(x[i].c_str()) : 0, q = i < y.size() ? atoi(y[i].c_str()) : 0; if (p != q) return p > q; } return false; }
static bool fetch(const string& link, string& body, size_t most) {
    wstring u = wide(link); URL_COMPONENTS c{ sizeof c }; wchar_t host[256], path[4096]; c.lpszHostName = host; c.dwHostNameLength = 256; c.lpszUrlPath = path; c.dwUrlPathLength = 4096; if (!WinHttpCrackUrl(u.c_str(), 0, 0, &c)) return false;
    HINTERNET s = WinHttpOpen(L"FigDrop", WINHTTP_ACCESS_TYPE_DEFAULT_PROXY, 0, 0, 0), n = s ? WinHttpConnect(s, host, c.nPort, 0) : 0, r = n ? WinHttpOpenRequest(n, L"GET", path, 0, 0, 0, WINHTTP_FLAG_REFRESH | (c.nScheme == INTERNET_SCHEME_HTTPS ? WINHTTP_FLAG_SECURE : 0)) : 0; bool ok = false; body.clear();
    if (s) WinHttpSetTimeouts(s, 15000, 15000, 30000, 30000);
    if (r && WinHttpSendRequest(r, 0, 0, 0, 0, 0, 0) && WinHttpReceiveResponse(r, 0)) { DWORD code = 0, z = 4; WinHttpQueryHeaders(r, WINHTTP_QUERY_STATUS_CODE | WINHTTP_QUERY_FLAG_NUMBER, 0, &code, &z, 0); char b[16384]; DWORD k = 0; ok = code == 200; while (ok) { if (!WinHttpReadData(r, b, sizeof b, &k)) ok = false; else if (!k) break; else { body.append(b, k); if (body.size() > most) ok = false; } } }
    if (r) WinHttpCloseHandle(r); if (n) WinHttpCloseHandle(n); if (s) WinHttpCloseHandle(s); return ok && !body.empty();
}
// Hỏi dịch vụ rút gọn link dẫn đi đâu. Không tự đi theo: dừng ngay khi thấy địa chỉ Figma.
static bool expandShort(string url, Link& out) {
    for (int hop = 0; hop < 5 && isShort(url); hop++) {
        wstring u = wide(url); URL_COMPONENTS c{ sizeof c }; wchar_t host[256], path[2048]; c.lpszHostName = host; c.dwHostNameLength = 256; c.lpszUrlPath = path; c.dwUrlPathLength = 2048; if (!WinHttpCrackUrl(u.c_str(), 0, 0, &c)) return false;
        bool tls = c.nScheme == INTERNET_SCHEME_HTTPS, ok = false; DWORD code = 0, z = 4; string to, body;
        HINTERNET s = WinHttpOpen(L"FigDrop", WINHTTP_ACCESS_TYPE_DEFAULT_PROXY, 0, 0, 0), n = s ? WinHttpConnect(s, host, c.nPort, 0) : 0, r = n ? WinHttpOpenRequest(n, L"GET", path, 0, 0, 0, tls ? WINHTTP_FLAG_SECURE : 0) : 0;
        if (s) WinHttpSetTimeouts(s, 3000, 3000, 3000, 3000);
        DWORD off = WINHTTP_DISABLE_REDIRECTS | WINHTTP_DISABLE_COOKIES; if (r) WinHttpSetOption(r, WINHTTP_OPTION_DISABLE_FEATURE, &off, sizeof off);
        if (r && WinHttpSendRequest(r, 0, 0, 0, 0, 0, 0) && WinHttpReceiveResponse(r, 0)) {
            ok = true; WinHttpQueryHeaders(r, WINHTTP_QUERY_STATUS_CODE | WINHTTP_QUERY_FLAG_NUMBER, 0, &code, &z, 0);
            wchar_t loc[4096]; DWORD k = sizeof loc; if (code >= 300 && code < 400 && WinHttpQueryHeaders(r, WINHTTP_QUERY_LOCATION, 0, loc, &k, 0)) to = utf8(loc);
            char b[8192]; if (code == 200) while (WinHttpReadData(r, b, sizeof b, &k) && k && body.size() < 300000) body.append(b, k);
        }
        if (r) WinHttpCloseHandle(r); if (n) WinHttpCloseHandle(n); if (s) WinHttpCloseHandle(s);
        if (!ok) return false;
        if (to.empty()) { vector<Link> v; if (parse(body, v) != Found::links || v.size() != 1 || v[0].web) return false; out = v[0]; return true; }   // t.co, lnkd.in: trang nhỏ ghi sẵn địa chỉ thật
        if (to[0] == '/') to = url.substr(0, url.find('/', url.find("://") + 3)) + to;
        if (clicked(to, out)) return true;
        url = to;
    }
    return false;
}
enum ShortFrom { fromClick, fromCopy, fromDrop };
struct ShortJob { string url; ShortFrom from; DWORD clip; Link link; bool ok = false; };
static void askShort(HWND to, const string& url, ShortFrom from, DWORD clip = 0) { std::thread([=] { auto j = new ShortJob{ url, from, clip }; j->ok = expandShort(url, j->link); if (!PostMessageW(to, WM_SHORT, 0, (LPARAM)j)) delete j; }).detach(); }
static string sha256(const string& d) { BCRYPT_ALG_HANDLE a; UCHAR h[32]; if (BCryptOpenAlgorithmProvider(&a, BCRYPT_SHA256_ALGORITHM, 0, 0)) return ""; BCRYPT_HASH_HANDLE x; string out; if (!BCryptCreateHash(a, &x, 0, 0, 0, 0, 0)) { if (!BCryptHashData(x, (PUCHAR)d.data(), (ULONG)d.size(), 0) && !BCryptFinishHash(x, h, 32, 0)) for (UCHAR c : h) { char t[3]; sprintf(t, "%02x", c); out += t; } BCryptDestroyHash(x); } BCryptCloseAlgorithmProvider(a, 0); return out; }
static string jsonText(const string& b, const char* key, size_t from, size_t* at = nullptr) { string k = string("\"") + key + "\""; size_t i = b.find(k, from); if (i == string::npos) return ""; i = b.find_first_not_of(" \t\r\n:", i + k.size()); if (i == string::npos || b[i] != '"') return ""; size_t e = b.find('"', i + 1); if (at) *at = e; return e == string::npos ? "" : b.substr(i + 1, e - i - 1); }
static Release readRelease(const string& b) {
    Release r; string t = jsonText(b, "tag_name", 0); if (!t.empty() && t[0] == 'v') t = t.substr(1); if (t.empty() || t.find_first_not_of("0123456789.") != string::npos) return r;
    size_t i = b.find("\"assets\""), e = 0; if (i == string::npos) return r;
    for (;;) { string n = jsonText(b, "name", i, &e); if (n.empty()) return r; i = e; if (n == "FigDrop.exe") break; }
    string d = jsonText(b, "digest", i), f = jsonText(b, "browser_download_url", i); if (!starts(d, "sha256:") || !starts(f, FILE_URL)) return r;
    r.version = t; r.sha = lower(d.substr(7)); r.file = f; r.ok = true; return r;
}
static bool updateTests() {
    string g = string("{\"tag_name\": \"v9.1\",\"assets\":[{\"name\":\"FigDrop-mac.zip\",\"digest\":\"sha256:00\",\"browser_download_url\":\"x\"},{\"name\":\"FigDrop.exe\",\"digest\":\"sha256:AB\",\"browser_download_url\":\"") + FILE_URL + "v9.1/FigDrop.exe\"}]}", bad = swapAll(g, FILE_URL, "https://example.com/"), none = swapAll(g, "sha256:AB", "");
    Release r = readRelease(g); bool ok = newerThan("2.10", "2.9") && newerThan("2.3", "2.2.9") && !newerThan("2.3", "2.3") && r.ok && r.version == "9.1" && r.sha == "ab" && !readRelease(bad).ok && !readRelease(none).ok && starts(sha256("abc"), "ba7816bf");
    printf(ok ? "Kiem tra cap nhat: dat\n" : "Kiem tra cap nhat: co loi\n"); return ok;
}
static void checkUpdate(HWND to, bool manual) { if (!*REPO) return; std::thread([to, manual] { for (;;) { string b; Release* r = new Release; if (fetch(API_URL, b, 2000000)) *r = readRelease(b); r->manual = manual; if (!PostMessageW(to, WM_UPDATE, 0, (LPARAM)r)) delete r; if (manual) return; Sleep(24 * 3600 * 1000); } }).detach(); }
// Tải bản mới, đối chiếu mã kiểm tra, rồi chạy nó: bản mới tự đóng bản cũ và chép đè.
static void downloadUpdate(HWND to, Release r) {
    std::thread([to, r] {
        int why = 1; string b; wchar_t dir[MAX_PATH]; GetTempPathW(MAX_PATH, dir); wstring f = wstring(dir) + L"FigDrop-moi.exe";
        if (fetch(r.file, b, 60000000)) { why = 2; if (sha256(b) == r.sha) { why = 3; if (FILE* o = _wfopen(f.c_str(), L"wb")) { bool w = fwrite(b.data(), 1, b.size(), o) == b.size(); w &= fclose(o) == 0; if (w && (INT_PTR)ShellExecuteW(0, L"open", f.c_str(), L"--updated", 0, SW_SHOWNORMAL) > 32) why = 0; } } }
        PostMessageW(to, WM_GOT, why, 0);
    }).detach();
}

// ---------- trình duyệt mặc định ----------
static wstring currentBrowserId() {
    wstring base = L"Software\\Microsoft\\Windows\\Shell\\Associations\\UrlAssociations\\https\\";
    wstring a = regGet(HKEY_CURRENT_USER, base + L"UserChoiceLatest\\ProgId", L"ProgId");
    return a.empty() ? regGet(HKEY_CURRENT_USER, base + L"UserChoice", L"ProgId") : a;
}
static bool catching() { return currentBrowserId() == PROGID; }
static void rememberBrowser() { wstring b = currentBrowserId(); if (!b.empty() && b != PROGID) regSet(SETTINGS, L"browser", b); }
static void registerBrowser() {
    wstring exe = homeExe(), cmd = L"\"" + exe + L"\" \"%1\"", ic = exe + L",0", caps = wstring(CLIENT) + L"\\Capabilities", cls = wstring(L"Software\\Classes\\") + PROGID;
    regSet(cls, L"", L"FigDrop URL"); regSet(cls, L"URL Protocol", L""); regSet(cls + L"\\DefaultIcon", L"", ic); regSet(cls + L"\\shell\\open\\command", L"", cmd);
    regSet(CLIENT, L"", L"FigDrop"); regSet(wstring(CLIENT) + L"\\DefaultIcon", L"", ic); regSet(wstring(CLIENT) + L"\\shell\\open\\command", L"", L"\"" + exe + L"\"");
    regSet(caps, L"ApplicationName", L"FigDrop"); regSet(caps, L"ApplicationIcon", ic); regSet(caps, L"ApplicationDescription", L"M\u1EDF link Figma th\u1EB3ng trong app, link kh\u00E1c v\u1EC1 tr\u00ECnh duy\u1EC7t c\u0169.");
    for (auto p : { L"http", L"https" }) regSet(caps + L"\\URLAssociations", p, PROGID);
    for (auto p : { L".htm", L".html" }) regSet(caps + L"\\FileAssociations", p, PROGID);
    regSet(caps + L"\\StartMenu", L"StartMenuInternet", L"FigDrop"); regSet(L"Software\\RegisteredApplications", L"FigDrop", caps);
    SHChangeNotify(SHCNE_ASSOCCHANGED, SHCNF_IDLIST, 0, 0);
}
static void openSettings(bool us) { ShellExecuteW(0, L"open", us ? L"ms-settings:defaultapps?registeredAppUser=FigDrop" : L"ms-settings:defaultapps", 0, 0, SW_SHOWNORMAL); }
static bool runBrowser(const wstring& progId, const wstring& url) {
    wstring cmd = progId.empty() || progId == PROGID ? L"" : regGet(HKEY_CLASSES_ROOT, progId + L"\\shell\\open\\command", L""); if (cmd.empty()) return false;
    wchar_t ex[4096]; ExpandEnvironmentStringsW(cmd.c_str(), ex, 4096); int n; LPWSTR* a = CommandLineToArgvW(ex, &n); if (!a || n < 1) return false;
    wstring args; bool put = false;
    for (int i = 1; i < n; i++) { wstring s = a[i]; size_t k = s.find(L"%1"); if (k != wstring::npos) { s.replace(k, 2, url); put = true; } args += (args.empty() ? L"\"" : L" \"") + s + L"\""; }
    if (!put) args += L" \"" + url + L"\"";
    bool ok = (INT_PTR)ShellExecuteW(0, L"open", a[0], args.c_str(), 0, SW_SHOWNORMAL) > 32; LocalFree(a); return ok;
}
static void openWeb(const string& u) {
    wstring url = wide(u); for (wchar_t c : url) if (c == L'"' || c < 32) return;   // không cho chèn thêm tham số
    if (!catching()) { ShellExecuteW(0, L"open", url.c_str(), 0, 0, SW_SHOWNORMAL); return; }
    for (auto& id : { regGet(HKEY_CURRENT_USER, SETTINGS, L"browser"), wstring(L"ChromeHTML"), wstring(L"MSEdgeHTM") }) if (runBrowser(id, url)) return;
}
static bool figmaInstalled() { return !regGet(HKEY_CLASSES_ROOT, L"figma\\shell\\open\\command", L"").empty(); }

// ---------- chữ và khung nội dung ----------
static float S = 1; static bool LIGHT = false;
static Icon iconFor(const Link& l) { return l.web ? icons::globe() : l.kind == "FigJam" ? icons::board() : icons::pen(); }
static Layer rowFace(const Icon& ic, const wstring& t, const wstring& d, bool onColor, bool go, float w, float h) {
    Layer l; l.init(w, h, S); V3 ink = onColor || LIGHT ? INK : WHITE; float m = h / 2;
    l.box({ 12, m - 22, 44, 44 }, 13, onColor || LIGHT ? V3{ 0, 0, 0 } : WHITE, onColor ? .1f : LIGHT ? .08f : .15f); l.path(ic, 12 + 10.5f, m - 11.5f, .96f, 1.9f, ink, 1);
    float tw = w - 68 - (go ? 64 : 16); l.text(t, { 68, m - 21, tw, 21 }, 15, 600, ink, 1); l.text(d, { 68, m, tw, 19 }, 13, 400, ink, .85f);
    if (go) { l.box({ w - 52, m - 18, 36, 36 }, 18, LIME, 1); l.path(icons::up(), w - 34 - 9.6f, m - 9.6f, .8f, 2.2f, INK, 1); }
    return l;
}
static void button(Layer& l, const wstring& t, float right, float y, bool yes, int id, float hh = 38, float* leftOut = nullptr) {
    Layer probe; probe.init(1, 1, S); float w = probe.text(t, { 0, 0, 300, 20 }, 14, 600, WHITE, 1) + 34; Rect r{ right - w, y, w, hh };
    l.box(r, hh / 2, yes ? LIME : LIGHT ? V3{ 0, 0, 0 } : WHITE, yes ? 1 : LIGHT ? .09f : .16f); l.text(t, { r.x, y + hh / 2 - 10, w, 21 }, 14, 600, yes || LIGHT ? INK : WHITE, 1, DT_SINGLELINE | DT_CENTER); l.hits.push_back({ r, id }); if (leftOut) *leftOut = r.x;
}
static bool startsAtLogin() { return !regGet(HKEY_CURRENT_USER, RUNKEY, L"FigDrop").empty(); }
static const float GUIDE_H[4] = { 148, 272, 236, 286 };
static Layer guideFace(int i) {
    const wchar_t* T[4] = { L"Thử một link trước nhé", L"Bấm link là vào thẳng Figma", L"Lỡ mở trên web cũng kéo về được", L"Xong, dùng được rồi" };
    const wchar_t* P[4] = { L"Copy link mẫu này rồi nhìn lên mép trên màn hình.", L"Windows sẽ mở phần Cài đặt. Bạn bấm “Đặt mặc định” cho FigDrop, app chỉ đứng ra chia link.", L"Khi tab đang mở là file Figma, giọt kính sẽ hỏi bạn có chuyển sang app không.", L"Muốn đổi lại thì bấm icon FigDrop ở góc dưới bên phải." };
    float w = 420, h = GUIDE_H[i]; Layer l; l.init(w, h, S); V3 ink = LIGHT ? INK : WHITE, pl = LIGHT ? V3{ 0, 0, 0 } : WHITE;
    l.text(T[i], { 20, 16, w - 110, 26 }, 18, 600, ink, 1); float py = 43, ph = i == 1 || i == 2 ? 42 : 22; l.text(P[i], { 20, py, w - 40, ph }, 14, 400, ink, .9f, DT_WORDBREAK);
    float dx = w - 20; for (int k = 3; k >= 0; k--) { float ww = k == i ? 18 : 7; dx -= ww; l.box({ dx, 26, ww, 7 }, 3.5f, ink, k == i ? 1 : .32f); dx -= 5; }
    float y = py + ph + 10; int rows = i == 1 ? 2 : i == 3 ? 3 : 1; l.box({ 20, y, w - 40, rows * 38.f + 6 }, 16, pl, LIGHT ? .06f : .12f);
    auto sep = [&](int k) { l.box({ 34, y + 3 + k * 38.f, w - 68, 1 }, .5f, pl, .16f); };
    if (i == 0) { l.path(icons::link(), 32, y + 11, .9f, 1.9f, ink, 1); l.text(L"figma.com/design/link-mau", { 62, y + 12, 230, 20 }, 14, 400, ink, 1); button(l, L"Copy", w - 30, y + 7, true, 1, 30); }
    if (i == 1) { Icon ic[2] = { icons::pen(), icons::globe() }; const wchar_t* a[2] = { L"Link Figma", L"Link khác" }, *b[2] = { L"Figma desktop", L"Trình duyệt cũ" };
        for (int k = 0; k < 2; k++) { float ry = y + 3 + k * 38.f; if (k) sep(k); l.path(ic[k], 32, ry + 8, .9f, 1.8f, ink, 1); l.text(a[k], { 62, ry + 9, 150, 20 }, 14, 400, ink, 1); l.text(b[k], { 200, ry + 9, w - 234, 20 }, 14, 600, ink, 1, DT_SINGLELINE | DT_RIGHT); } }
    if (i == 2) { l.path(icons::globe(), 32, y + 11, .9f, 1.8f, ink, 1); l.text(L"Chỉ đọc địa chỉ tab, không lưu, không gửi đi", { 62, y + 12, w - 96, 20 }, 14, 400, ink, 1); }
    if (i == 3) { const wchar_t* a[3] = { L"Bấm link mở thẳng Figma", L"Nhận ra file trên web", L"Tự chạy khi mở máy" }; bool on[3] = { catching(), flag(L"web", false), startsAtLogin() };
        for (int k = 0; k < 3; k++) { float ry = y + 3 + k * 38.f; if (k) sep(k); l.text(a[k], { 34, ry + 9, 270, 20 }, 14, 400, ink, 1); Rect r{ w - 76, ry + 6.5f, 42, 25 }; l.box(r, 12.5f, on[k] ? V3{ .36f, .67f, .12f } : pl, on[k] ? 1 : .28f); l.box({ r.x + (on[k] ? 20 : 3), r.y + 3, 19, 19 }, 9.5f, WHITE, 1); l.hits.push_back({ { 20, ry, w - 40, 38 }, 10 + k }); } }
    if (i == 1 || i == 2) { float lx; button(l, i == 1 ? L"Mở Cài đặt" : L"Bật", w - 20, h - 54, true, 3, 38, &lx); button(l, L"Để sau", lx - 8, h - 54, false, 2); }
    if (i == 3) button(l, L"Bắt đầu dùng", w - 20, h - 54, true, 4);
    return l;
}

// ---------- app ----------
struct App {
    HWND wnd = 0; Island is; HDC mem = 0; HBITMAP bmp = 0; uint32_t* bits = nullptr; int pw = 0, ph = 0; POINT at{}; RECT mon{};
    vector<Link> offered; bool pressed = false, trying = false, guiding = false, zone = false, dragIn = false, shown = false; int step = -1;
    DWORD clipSeq = 0;  TabWatch tabs; bool tabBusy = false; ULONGLONG lastTab = 0; LARGE_INTEGER freq{}, last{}; Release rel; bool offerUp = false, loading = false;

    void pickMonitor() {
        POINT p; GetCursorPos(&p); HMONITOR m = MonitorFromPoint(p, MONITOR_DEFAULTTOPRIMARY); MONITORINFO mi{ sizeof mi }; GetMonitorInfoW(m, &mi); mon = mi.rcMonitor;
        HDC dc = GetDC(0); int dpi = GetDeviceCaps(dc, LOGPIXELSX); ReleaseDC(0, dc);
        if (HMODULE sc = LoadLibraryW(L"shcore.dll")) { typedef HRESULT(WINAPI * F)(HMONITOR, int, UINT*, UINT*); if (F f = (F)(void*)GetProcAddress(sc, "GetDpiForMonitor")) { UINT a, b; if (f(m, 0, &a, &b) == S_OK) dpi = a; } }
        S = is.scale = dpi / 96.f; int nw = (int)(Island::W * S), nh = (int)(Island::H * S); at = { (mon.left + mon.right - nw) / 2, mon.top };
        if (nw != pw || nh != ph) { if (bmp) DeleteObject(bmp); if (!mem) mem = CreateCompatibleDC(0); BITMAPINFO bi{}; bi.bmiHeader = { sizeof(BITMAPINFOHEADER), nw, -nh, 1, 32, BI_RGB }; bmp = CreateDIBSection(mem, &bi, DIB_RGB_COLORS, (void**)&bits, 0, 0); SelectObject(mem, bmp); pw = nw; ph = nh; }
    }
    void snapshot() {
        if (shown) { ShowWindow(wnd, SW_HIDE); DwmFlush(); }
        pickMonitor(); HDC s = GetDC(0); BitBlt(mem, 0, 0, pw, ph, s, at.x, at.y, SRCCOPY); GdiFlush(); ReleaseDC(0, s);
        is.setBackdrop(bits, pw, ph); LIGHT = is.light;
    }
    void push() { SIZE z{ pw, ph }; POINT o{}; BLENDFUNCTION b{ AC_SRC_OVER, 0, 255, AC_SRC_ALPHA }; UpdateLayeredWindow(wnd, 0, &at, &z, mem, &o, 0, &b, ULW_ALPHA); if (!shown || zone) { ShowWindow(wnd, SW_SHOWNOACTIVATE); SetWindowPos(wnd, HWND_TOPMOST, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE); shown = true; } }
    void hide() { ShowWindow(wnd, SW_HIDE); shown = false; zone = false; }
    // Vùng bắt kéo thả vô hình, chỉ tồn tại khi đang giữ chuột gần mép trên.
    void showZone() { pickMonitor(); std::fill(bits, bits + (size_t)pw * ph, 0u); int hh = (int)(180 * S); std::fill(bits, bits + (size_t)pw * hh, 0x01000000u); zone = true; shown = false; push(); zone = true; }
    void setup() {
        QueryPerformanceFrequency(&freq); BOOL an = TRUE; SystemParametersInfoW(SPI_GETCLIENTAREAANIMATION, 0, &an, 0); is.calm = !an;
        is.snapshot = [this] { snapshot(); }; is.onHidden = [this] { hide(); offered.clear(); offerUp = false; guiding = false; };
        is.onExpire = [this] { if (trying) { trying = false; guide(0); } else { offered.clear(); offerUp = false; } };
    }
    void start() { QueryPerformanceCounter(&last); }
    void ask(const vector<Link>& v, const wstring& d) { offered = v; offerUp = false; bool f = is.wake(); start(); wstring n = v.size() == 1 ? wide(v[0].name) : std::to_wstring(v.size()) + L" file Figma"; is.doOffer(rowFace(iconFor(v[0]), n, d, false, true, 380, 68), 380, 68, 6, true, f); }
    void hello() { offered.clear(); bool f = is.wake(); start(); is.doOffer(rowFace(icons::link(), L"FigDrop đã sẵn sàng", L"Copy hoặc kéo link Figma lên đây", false, false, 380, 68), 380, 68, 3.5f, false, f); }
    void finish(const wstring& t, const wstring& d, bool ok, bool web = false, float x = -1e6f, float y = 0) { offered.clear(); offerUp = false; bool f = is.wake(); start(); is.doDone(rowFace(ok ? web ? icons::globe() : icons::ok() : icons::no(), t, d, true, false, 310, 68), ok, f, x, y); }
    void guide(int i) { bool f = is.wake(); start(); guiding = true; step = i; is.doGuide(guideFace(i), 420, GUIDE_H[i], f); }
    void offerUpdate() { offered.clear(); bool f = is.wake(); start(); is.doOffer(rowFace(icons::down(), L"Có bản mới " + wide(rel.version), L"Bấm để cập nhật, app tự mở lại", false, true, 380, 68), 380, 68, 10, true, f); offerUp = true; }
    void install() { if (loading) return; loading = true; offerUp = false; bool f = is.wake(); start(); is.doOffer(rowFace(icons::down(), L"Đang tải bản " + wide(rel.version), L"App sẽ tự mở lại sau giây lát", false, false, 380, 68), 380, 68, 60, false, f); downloadUpdate(wnd, rel); }
    void onUpdate(const Release& r) { if (!r.ok) { if (r.manual) finish(L"Chưa kiểm tra được", L"Thử lại khi có mạng", false); return; } bool isNew = newerThan(r.version, VERSION); rel = isNew ? r : Release(); if (r.manual) { if (isNew) offerUpdate(); else finish(L"Đang là bản mới nhất", L"FigDrop " + wide(VERSION), true); } }
    void onGot(int why) { if (!why) return; loading = false; if (why == 3) { finish(L"Chưa tự thay được app", L"Mình mở trang tải để bạn cài tay", false); openWeb("https://github.com/" REPO "/releases/latest"); } else finish(why == 1 ? L"Chưa tải được bản mới" : L"File tải về không đúng", why == 1 ? L"Kiểm tra mạng rồi thử lại" : L"Bản cũ vẫn giữ nguyên", false); }
    void announce() { if (!rel.ok || loading || guiding || dragIn || zone || is.mode != Island::hidden || !flag(L"guided", false) || utf8(regGet(HKEY_CURRENT_USER, SETTINGS, L"announced")) == rel.version) return; regSet(SETTINGS, L"announced", wide(rel.version)); offerUpdate(); }
    Layer boxFace(bool on) { return rowFace(icons::down(), on ? L"Thả ra để mở" : L"Thả link vào đây", L"Mở thẳng trong Figma desktop", on, false, 330, 92); }

    void remember(const Link& l) { string all = utf8(regGet(HKEY_CURRENT_USER, SETTINGS, L"recents")), out = l.name + "\t" + l.url + "\n"; int n = 1; for (auto& r : split(all, '\n')) if (n < 8 && r.size() < 200 && r.substr(r.find('\t') + 1) != l.url) { out += r + "\n"; n++; } regSet(SETTINGS, L"recents", wide(out)); }
    void open(vector<Link> v, float x = -1e6f, float y = 0) {
        if (trying) { trying = false; finish(L"Đang mở trong Figma", L"Link mẫu", true, false, x, y); guiding = true; is.at(1.1f, [this] { guide(1); }); return; }
        vector<Link> files, web; for (auto& l : v) { (l.web ? web : files).push_back(l); remember(l); tabs.seen[l.key()] = GetTickCount64() / 1000.0; }
        for (auto& l : web) openWeb(l.url);
        if (files.empty()) { finish(L"Đang mở trên web", wide(web[0].name), true, true, x, y); return; }
        if (!figmaInstalled()) { finish(L"Chưa cài Figma desktop", L"Cài app Figma rồi thử lại", false, false, x, y); return; }
        finish(L"Đang mở trong Figma", files.size() == 1 ? wide(files[0].name) : std::to_wstring(files.size()) + L" file", true, false, x, y);
        float t = 0; for (auto& l : files) { if (t == 0) launch(l); else is.at(t, [this, l] { launch(l); }); t += .8f; if (t > 1) break; }
        for (size_t i = 2; i < files.size(); i++) launch(files[i]);
    }
    void launch(const Link& l) { AllowSetForegroundWindow(ASFW_ANY); if ((INT_PTR)ShellExecuteW(0, L"open", wide(l.url).c_str(), 0, 0, SW_SHOWNORMAL) <= 32) finish(L"Figma không mở được link", wide(l.name), false); }
    void handle(const wstring& t, float x = -1e6f, float y = 0) { string sh = onlyShort(utf8(t)); if (!sh.empty()) { bool f = is.wake(); start(); is.doOffer(rowFace(icons::down(), L"Đang xem link rút gọn", L"Chờ một chút", false, false, 380, 68), 380, 68, 15, false, f); askShort(wnd, sh, fromDrop); return; } vector<Link> v; switch (parse(utf8(t), v)) { case Found::none: finish(L"Không thấy link Figma", L"Thử lại với link figma.com", false, false, x, y); break; case Found::unsupported: finish(L"Link chỉ mở được trên web", L"Figma desktop không nhận link này", false, false, x, y); break; default: open(v, x, y); } }
    string bounceKey; int bounceCount = 0; ULONGLONG bounceAt = 0;
    // Figma nhận link bạn bấm rồi đẩy ra trình duyệt thì vẫn đưa vào app. Đẩy trả quá 3 lần liền thì để web.
    bool mine(const string& url, bool fromFigma, Link& l) { if (fromFigma && !bouncedByFigma(url)) return false; if (!figmaInstalled() || !clicked(url, l)) return false; if (!fromFigma) return true; ULONGLONG n = GetTickCount64(); bounceCount = bounceKey == l.key() && n - bounceAt < 4000 ? bounceCount + 1 : 1; bounceKey = l.key(); bounceAt = n; return bounceCount <= 3; }
    void clickedLink(const string& url, bool fromFigma) { Link l; if (mine(url, fromFigma, l)) { trying = false; guiding = false; open({ l }); } else if (!fromFigma && figmaInstalled() && isShort(url)) askShort(wnd, url, fromClick); else if (starts(lower(url), "http://") || starts(lower(url), "https://") || starts(lower(url), "file:")) openWeb(url); else hello(); }

    void onShort(const ShortJob& j) {
        if (j.from == fromClick) { if (j.ok) { trying = false; guiding = false; open({ j.link }); } else openWeb(j.url); }
        else if (j.from == fromDrop) { if (j.ok) open({ j.link }); else finish(L"Không thấy link Figma", L"Link rút gọn này dẫn đi nơi khác", false); }
        else if (j.ok && j.clip == clipSeq && !guiding && !dragIn) ask({ j.link }, wide(j.link.kind) + L", bấm để mở");
    }
    wstring clipText() { wstring s; if (!OpenClipboard(wnd)) return s; if (HANDLE h = GetClipboardData(CF_UNICODETEXT)) if (auto p = (const wchar_t*)GlobalLock(h)) { s = p; GlobalUnlock(h); } CloseClipboard(); return s; }
    void onClip() {
        static UINT skip1 = RegisterClipboardFormatW(L"ExcludeClipboardContentFromMonitorProcessing"), skip2 = RegisterClipboardFormatW(L"Clipboard Viewer Ignore");
        DWORD q = GetClipboardSequenceNumber(); if (q == clipSeq) return; clipSeq = q; if (!flag(L"copy", true) || guiding || dragIn) return;
        if (IsClipboardFormatAvailable(skip1) || IsClipboardFormatAvailable(skip2) || !IsClipboardFormatAvailable(CF_UNICODETEXT)) return;
        DWORD pid = 0; GetWindowThreadProcessId(GetClipboardOwner(), &pid); if (starts(utf8(processName(pid)), "figma")) return;   // copy từ Figma là để gửi người khác
        wstring t = clipText(); vector<Link> v; if (string sh = onlyShort(utf8(t)); !sh.empty()) { askShort(wnd, sh, fromCopy, q); return; } if (t.size() > 4000 || parse(utf8(t), v) != Found::links) return;
        ask(v, v[0].web ? L"Community, mở trên web" : wide(v[0].kind) + L", bấm để mở");
    }
    // Nhận ra tab Figma trong trình duyệt. Chỉ hỏi địa chỉ khi tiêu đề cửa sổ có chữ Figma.
    void lookTab() {
        if (!flag(L"web", false) || guiding || tabBusy || GetTickCount64() - lastTab < 800) return; lastTab = GetTickCount64();
        HWND f = GetForegroundWindow(); wchar_t t[512]; GetWindowTextW(f, t, 512); if (!wcsstr(t, L"Figma")) { tabs.current.clear(); return; }
        DWORD pid; GetWindowThreadProcessId(f, &pid); wstring n = processName(pid); bool ok = false;
        for (auto b : { L"chrome.exe", L"msedge.exe", L"brave.exe", L"browser.exe", L"vivaldi.exe", L"opera.exe", L"arc.exe", L"firefox.exe", L"zen.exe", L"librewolf.exe", L"waterfox.exe", L"floorp.exe", L"chromium.exe", L"whale.exe", L"comet.exe", L"dia.exe", L"atlas.exe", L"thorium.exe" }) ok |= n == b; if (!ok) return;
        tabBusy = true; HWND to = wnd;
        std::thread([f, to] {
            wstring* out = new wstring; CoInitializeEx(0, COINIT_MULTITHREADED); IUIAutomation* ui = 0;
            if (SUCCEEDED(CoCreateInstance(__uuidof(CUIAutomation), 0, CLSCTX_INPROC_SERVER, __uuidof(IUIAutomation), (void**)&ui)) && ui) {
                IUIAutomationElement *root = 0, *e = 0; IUIAutomationCondition* c = 0; VARIANT v; VariantInit(&v); v.vt = VT_I4; v.lVal = UIA_EditControlTypeId;
                if (SUCCEEDED(ui->ElementFromHandle(f, &root)) && root && SUCCEEDED(ui->CreatePropertyCondition(UIA_ControlTypePropertyId, v, &c)) && SUCCEEDED(root->FindFirst(TreeScope_Descendants, c, &e)) && e) { VARIANT r; VariantInit(&r); if (SUCCEEDED(e->GetCurrentPropertyValue(UIA_ValueValuePropertyId, &r)) && r.vt == VT_BSTR && r.bstrVal) *out = r.bstrVal; VariantClear(&r); }
                if (e) e->Release(); if (c) c->Release(); if (root) root->Release(); ui->Release();
            }
            CoUninitialize(); if (!PostMessageW(to, WM_TAB, 0, (LPARAM)out)) delete out;
        }).detach();
    }
    void onTab(const wstring& u) {
        tabBusy = false; Link l; auto what = tabs.step(utf8(u), GetTickCount64() / 1000.0, l);
        if (what == TabWatch::jump && !guiding) open({ l });   // vừa bấm Open in Figma ở trang Community
        else if (what == TabWatch::ask) { if (is.mode != Island::hidden || dragIn) tabs.retry(l.key()); else ask({ l }, L"Đang mở trên web, chuyển sang Figma?"); }
    }

    void idle() {
        bool held = GetAsyncKeyState(VK_LBUTTON) & 0x8000; POINT p; GetCursorPos(&p); static POINT from{}; static bool was = false; if (held && !was) from = p; was = held;
        if (!held) { if (zone && !dragIn) hide(); }
        else if (!shown && !zone && is.mode == Island::hidden && hypotf((float)(p.x - from.x), (float)(p.y - from.y)) > 12) { HMONITOR m = MonitorFromPoint(p, MONITOR_DEFAULTTONEAREST); MONITORINFO mi{ sizeof mi }; GetMonitorInfoW(m, &mi); int c = (mi.rcMonitor.left + mi.rcMonitor.right) / 2; if (p.y - mi.rcMonitor.top < 170 * S && abs(p.x - c) < 240 * S) showZone(); }
        lookTab(); announce();
    }
    void local(float& x, float& y) { POINT p; GetCursorPos(&p); x = (p.x - at.x) / S; y = (p.y - at.y) / S; }
    bool frame() {
        if (is.mode == Island::hidden) return false; LARGE_INTEGER n; QueryPerformanceCounter(&n); float dt = std::min(.04f, (float)(n.QuadPart - last.QuadPart) / freq.QuadPart); last = n; float x, y; local(x, y);
        if (dragIn) { float far_ = hypotf((x - Island::W / 2) * .75f, y); if (is.mode == Island::nearby && far_ < 150) is.doBox(boxFace(false)); is.follow(x, y); }
        bool hover = is.drop().has(x, y), still = is.resting() && !is.dirty && !pressed, rest = still && (is.mode != Island::offer || hover), slow = still && is.mode == Island::offer && !hover; is.tick(dt, hover, pressed); if (slow) Sleep(28); if (is.mode == Island::hidden) return false;
        if (!rest || !shown) { is.dirty = false; is.render(bits); push(); } else Sleep(12);
        return true;
    }
    void click(float x, float y) {
        if (is.mode == Island::offer && is.drop().has(x, y)) { if (trying) open({}, x, y); else if (offerUp) install(); else if (offered.empty()) is.close(); else { auto v = offered; open(v, x, y); } return; }
        if (is.mode != Island::guide) return; int id = is.hit(x, y);
        if (id == 1) { trying = true; Link l; l.name = "Link m\xE1\xBA\xABu"; l.kind = "Figma Design"; ask({ l }, L"Figma Design, bấm để mở"); }
        if (id == 2) guide(step + 1);
        if (id == 3) { if (step == 1) { rememberBrowser(); registerBrowser(); openSettings(true); } else setFlag(L"web", true); guide(step + 1); }
        if (id == 4) { setFlag(L"guided", true); is.close(); }
        if (id >= 10) { toggle(id - 10); is.face = guideFace(3); is.dirty = true; }
    }
    void toggle(int k) {
        if (k == 0) { bool on = catching(); if (!on) { rememberBrowser(); registerBrowser(); } openSettings(!on); }
        if (k == 1) setFlag(L"web", !flag(L"web", false));
        if (k == 2) { if (startsAtLogin()) RegDeleteKeyValueW(HKEY_CURRENT_USER, RUNKEY, L"FigDrop"); else regSet(RUNKEY, L"FigDrop", L"\"" + homeExe() + L"\" --quiet"); }
        if (k == 3) setFlag(L"copy", !flag(L"copy", true));
    }
    void uninstall() {
        if (MessageBoxW(0, L"Gỡ FigDrop khỏi máy này?\n\nHãy chọn lại trình duyệt mặc định trước nếu FigDrop đang bắt link. Sau khi bấm OK, bạn xóa nốt thư mục vừa mở ra.", L"FigDrop", MB_OKCANCEL | MB_ICONQUESTION | MB_TOPMOST) != IDOK) return;
        if (catching()) { openSettings(false); return; }
        RegDeleteKeyValueW(HKEY_CURRENT_USER, RUNKEY, L"FigDrop"); RegDeleteKeyValueW(HKEY_CURRENT_USER, L"Software\\RegisteredApplications", L"FigDrop"); RegDeleteTreeW(HKEY_CURRENT_USER, CLIENT); RegDeleteTreeW(HKEY_CURRENT_USER, (wstring(L"Software\\Classes\\") + PROGID).c_str()); RegDeleteTreeW(HKEY_CURRENT_USER, SETTINGS);
        wstring d = homeExe(); ShellExecuteW(0, L"open", L"explorer.exe", (L"/select,\"" + d + L"\"").c_str(), 0, SW_SHOWNORMAL); DestroyWindow(wnd);
    }
    void menu() {
        HMENU m = CreatePopupMenu(); auto add = [&](int id, const wstring& t, bool on = false) { AppendMenuW(m, MF_STRING | (on ? MF_CHECKED : 0), id, t.c_str()); }; auto line = [&] { AppendMenuW(m, MF_SEPARATOR, 0, 0); };
        if (rel.ok) { add(60, L"Cập nhật lên bản " + wide(rel.version)); line(); }
        add(1, L"Mở link vừa copy"); auto rec = split(utf8(regGet(HKEY_CURRENT_USER, SETTINGS, L"recents")), '\n');
        if (!rec.empty()) { line(); AppendMenuW(m, MF_STRING | MF_GRAYED, 0, L"Gần đây"); for (size_t i = 0; i < rec.size(); i++) add(100 + (int)i, swapW(wide(rec[i].substr(0, rec[i].find('\t'))))); add(2, L"Xóa danh sách gần đây"); }
        line(); add(10, L"Bấm link là mở thẳng Figma", catching()); add(11, L"Hỏi khi lỡ mở file trên web", flag(L"web", false)); add(13, L"Hỏi khi copy link Figma", flag(L"copy", true)); line(); add(12, L"Tự chạy khi mở máy", startsAtLogin()); add(3, L"Xem lại hướng dẫn"); if (*REPO) add(6, L"Kiểm tra bản mới (đang dùng " + wide(VERSION) + L")"); add(4, L"Gỡ cài đặt…"); add(5, L"Thoát");
        POINT p; GetCursorPos(&p); SetForegroundWindow(wnd); int id = TrackPopupMenu(m, TPM_RETURNCMD | TPM_RIGHTBUTTON, p.x, p.y, 0, wnd, 0); DestroyMenu(m); start();
        if (id == 1) handle(clipText()); if (id == 2) RegDeleteKeyValueW(HKEY_CURRENT_USER, SETTINGS, L"recents"); if (id == 3) { trying = false; guide(0); } if (id == 4) uninstall(); if (id == 5) DestroyWindow(wnd); if (id >= 10 && id < 20) toggle(id - 10);
        if (id == 60) install(); if (id == 6) checkUpdate(wnd, true); if (id >= 100 && id < 100 + (int)rec.size()) handle(wide(rec[id - 100].substr(rec[id - 100].find('\t') + 1)));
    }
    static wstring swapW(wstring s) { wstring o; for (wchar_t c : s) { o += c; if (c == L'&') o += c; } return o; }
} app;

// ---------- kéo thả ----------
struct DropTarget : IDropTarget {
    LONG n = 1; bool good = false;
    HRESULT WINAPI QueryInterface(REFIID i, void** o) override { if (i == IID_IUnknown || i == IID_IDropTarget) { *o = this; AddRef(); return S_OK; } *o = 0; return E_NOINTERFACE; }
    ULONG WINAPI AddRef() override { return ++n; } ULONG WINAPI Release() override { return --n; }
    static wstring text(IDataObject* d) {
        for (CLIPFORMAT f : { (CLIPFORMAT)RegisterClipboardFormatW(L"UniformResourceLocatorW"), (CLIPFORMAT)CF_UNICODETEXT }) { FORMATETC e{ f, 0, DVASPECT_CONTENT, -1, TYMED_HGLOBAL }; STGMEDIUM m{}; if (d->GetData(&e, &m) == S_OK) { wstring s; if (auto p = (const wchar_t*)GlobalLock(m.hGlobal)) { s = p; GlobalUnlock(m.hGlobal); } ReleaseStgMedium(&m); if (!s.empty()) return s; } } return L"";
    }
    static DWORD fx(DWORD a) { return a & DROPEFFECT_COPY ? DROPEFFECT_COPY : a & DROPEFFECT_LINK ? DROPEFFECT_LINK : DROPEFFECT_NONE; }
    HRESULT WINAPI DragEnter(IDataObject* d, DWORD, POINTL, DWORD* e) override { FORMATETC f{ CF_HDROP, 0, DVASPECT_CONTENT, -1, TYMED_HGLOBAL }; good = d->QueryGetData(&f) != S_OK && !text(d).empty() && !app.guiding; if (good) { app.dragIn = true; app.zone = false; app.offered.clear(); app.is.wake(); app.is.doNear(); app.start(); } *e = DROPEFFECT_NONE; return S_OK; }
    HRESULT WINAPI DragOver(DWORD, POINTL, DWORD* e) override { float x, y; app.local(x, y); Rect r = app.is.drop(); bool in = good && (app.is.mode == Island::box || app.is.mode == Island::over) && Rect{ r.x - 8, r.y - 14, r.w + 16, r.h + 26 }.has(x, y); if (good && in != (app.is.mode == Island::over) && (app.is.mode == Island::box || app.is.mode == Island::over)) app.is.doLight(in, app.boxFace(in), x, y); *e = in ? fx(*e) : DROPEFFECT_NONE; return S_OK; }
    HRESULT WINAPI DragLeave() override { app.dragIn = false; if (good) app.is.close(); return S_OK; }
    HRESULT WINAPI Drop(IDataObject* d, DWORD, POINTL, DWORD* e) override { app.dragIn = false; float x, y; app.local(x, y); *e = fx(*e); if (app.is.mode == Island::over) app.handle(text(d), x, y); else app.is.close(); return S_OK; }
};

static void tray(DWORD what) { NOTIFYICONDATAW n{}; n.cbSize = sizeof n; n.hWnd = app.wnd; n.uID = 1; n.uFlags = NIF_ICON | NIF_MESSAGE | NIF_TIP; n.uCallbackMessage = WM_TRAY; n.hIcon = (HICON)LoadImageW(GetModuleHandleW(0), MAKEINTRESOURCEW(1), IMAGE_ICON, GetSystemMetrics(SM_CXSMICON), GetSystemMetrics(SM_CYSMICON), LR_SHARED); wcscpy(n.szTip, L"FigDrop"); Shell_NotifyIconW(what, &n); }
static LRESULT CALLBACK proc(HWND h, UINT m, WPARAM w, LPARAM l) {
    static UINT born = RegisterWindowMessageW(L"TaskbarCreated"); if (m == born) { tray(NIM_ADD); return 0; }
    float x = GET_X_LPARAM(l) / S, y = GET_Y_LPARAM(l) / S;
    switch (m) {
    case WM_MOUSEACTIVATE: return MA_NOACTIVATE;
    case WM_SETCURSOR: { float a, b; app.local(a, b); SetCursor(LoadCursor(0, (app.is.mode == Island::offer && (app.offerUp || !app.offered.empty())) || app.is.hit(a, b) ? IDC_HAND : IDC_ARROW)); return TRUE; }
    case WM_LBUTTONDOWN: app.pressed = true; return 0;
    case WM_LBUTTONUP: if (app.pressed) { app.pressed = false; app.click(x, y); } return 0;
    case WM_CLIPBOARDUPDATE: app.onClip(); return 0;
    case WM_TIMER: app.idle(); return 0;
    case WM_TRAY: if (l == WM_RBUTTONUP || l == WM_LBUTTONUP) app.menu(); return 0;
    case WM_TAB: { std::unique_ptr<wstring> s((wstring*)l); app.onTab(*s); return 0; }
    case WM_UPDATE: { std::unique_ptr<Release> r((Release*)l); app.onUpdate(*r); return 0; }
    case WM_SHORT: { std::unique_ptr<ShortJob> j((ShortJob*)l); app.onShort(*j); return 0; }
    case WM_GOT: app.onGot((int)w); return 0;
    case WM_COPYDATA: { auto c = (COPYDATASTRUCT*)l; string s((const char*)c->lpData, c->cbData); if (c->dwData == 1 || c->dwData == 2) app.clickedLink(s, c->dwData == 2); else if (!app.guiding) app.hello(); return 1; }
    case WM_CLOSE: DestroyWindow(h); return 0;
    case WM_DESTROY: tray(NIM_DELETE); RemoveClipboardFormatListener(h); RevokeDragDrop(h); PostQuitMessage(0); return 0;
    } return DefWindowProcW(h, m, w, l);
}

static void shortcut(const wstring& exe) {
    PWSTR p; if (SHGetKnownFolderPath(FOLDERID_Programs, 0, 0, &p)) return; wstring f = wstring(p) + L"\\FigDrop.lnk"; CoTaskMemFree(p); IShellLinkW* l = 0;
    if (SUCCEEDED(CoCreateInstance(CLSID_ShellLink, 0, CLSCTX_INPROC_SERVER, IID_IShellLinkW, (void**)&l))) { l->SetPath(exe.c_str()); l->SetDescription(L"FigDrop"); IPersistFile* q; if (SUCCEEDED(l->QueryInterface(IID_IPersistFile, (void**)&q))) { q->Save(f.c_str(), TRUE); q->Release(); } l->Release(); }
}

#ifdef FIGDROP_SHOTS
#include "shots.h"
#endif

int WINAPI wWinMain(HINSTANCE in, HINSTANCE, LPWSTR, int) {
    int n; LPWSTR* a = CommandLineToArgvW(GetCommandLineW(), &n); wstring arg = n > 1 ? a[1] : L"";
    if (arg == L"--test") { bool a = linkTests(), b = updateTests(), c = TabWatch::test(); return a && b && c ? 0 : 1; }
    if (auto f = (BOOL(WINAPI*)(HANDLE))(void*)GetProcAddress(GetModuleHandleW(L"user32.dll"), "SetProcessDpiAwarenessContext")) f((HANDLE)-4); else SetProcessDPIAware();
    OleInitialize(0);
#ifdef FIGDROP_SHOTS
    if (arg == L"--shots") return shots(a[2]);
#endif
    bool url = !arg.empty() && arg[0] != L'-'; HWND old = FindWindowW(CLS, 0); wstring me = exePath(), home = homeExe();
    if (!url && _wcsicmp(me.c_str(), home.c_str())) {   // chạy file vừa tải: tự chép vào chỗ cố định, thay bản cũ
        if (old) { DWORD pid; GetWindowThreadProcessId(old, &pid); HANDLE p = OpenProcess(SYNCHRONIZE, 0, pid); PostMessageW(old, WM_CLOSE, 0, 0); if (p) { WaitForSingleObject(p, 5000); CloseHandle(p); } }
        CreateDirectoryW(home.substr(0, home.find_last_of(L'\\')).c_str(), 0); bool ok = false; for (int i = 0; i < 20 && !(ok = CopyFileW(me.c_str(), home.c_str(), FALSE)); i++) Sleep(150);
        if (ok) { shortcut(home); ShellExecuteW(0, L"open", home.c_str(), arg == L"--updated" ? L"--updated" : 0, 0, SW_SHOWNORMAL); return 0; } old = 0;
    }
    if (old) {
        string s = url ? utf8(arg) : ""; bool fig = url && starts(utf8(processName(parentPid())), "figma"); COPYDATASTRUCT c{ url ? fig ? 2u : 1u : 3u, (DWORD)s.size(), &s[0] };
        DWORD pid; GetWindowThreadProcessId(old, &pid); AllowSetForegroundWindow(pid); SendMessageTimeoutW(old, WM_COPYDATA, 0, (LPARAM)&c, SMTO_ABORTIFHUNG, 4000, 0); return 0;
    }
    WNDCLASSEXW c{ sizeof c }; c.lpfnWndProc = proc; c.hInstance = in; c.lpszClassName = CLS; c.hIcon = LoadIconW(in, MAKEINTRESOURCEW(1)); RegisterClassExW(&c);
    app.wnd = CreateWindowExW(WS_EX_LAYERED | WS_EX_TOPMOST | WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE, CLS, L"FigDrop", WS_POPUP, 0, 0, 10, 10, 0, 0, in, 0);
    app.setup(); rememberBrowser(); tray(NIM_ADD); AddClipboardFormatListener(app.wnd); app.clipSeq = GetClipboardSequenceNumber(); DropTarget d; RegisterDragDrop(app.wnd, &d); SetTimer(app.wnd, T_IDLE, 60, 0); checkUpdate(app.wnd, false);
    { wchar_t t[MAX_PATH]; GetTempPathW(MAX_PATH, t); DeleteFileW((wstring(t) + L"FigDrop-moi.exe").c_str()); }
    if (url) app.clickedLink(utf8(arg), starts(utf8(processName(parentPid())), "figma")); else if (!flag(L"guided", false)) app.guide(0); else if (arg == L"--updated") app.finish(L"Đã cập nhật", L"Bạn đang dùng FigDrop " + wide(VERSION), true); else if (arg != L"--quiet") app.hello();
    MSG m; for (;;) {
        bool live = app.is.mode != Island::hidden;
        while (live ? PeekMessageW(&m, 0, 0, 0, PM_REMOVE) : GetMessageW(&m, 0, 0, 0)) { TranslateMessage(&m); DispatchMessageW(&m); if (!live && app.is.mode != Island::hidden) break; }
        if (m.message == WM_QUIT) break; if (app.frame()) { if (FAILED(DwmFlush())) Sleep(8); }
    }
    OleUninitialize(); return 0;
}
