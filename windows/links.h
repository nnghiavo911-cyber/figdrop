// Nhận ra link Figma và đổi sang dạng mở thẳng trong app desktop.
// Cùng luật với bản Mac (Links.swift). Sửa một bên thì sửa cả hai.
#pragma once
#include <string>
#include <map>
#include <vector>
#include <cctype>
#include <cstdio>

struct Link {
    std::string url, name, kind;
    bool web = false;
    std::string key() const {
        if (kind == "Community") return url;
        size_t a = url.find("://"); if (a == std::string::npos) return url;
        size_t b = url.find('/', a + 3); if (b == std::string::npos) return url;
        size_t c = url.find_first_of("/?", b + 1);
        return url.substr(b + 1, c == std::string::npos ? c : c - b - 1);
    }
};
enum class Found { none, unsupported, links };

inline std::string lower(std::string s) { for (char& c : s) c = (char)tolower((unsigned char)c); return s; }
inline bool starts(const std::string& s, const char* p) { return s.rfind(p, 0) == 0; }
inline std::string swapAll(std::string s, const std::string& a, const std::string& b) {
    for (size_t i = 0; (i = s.find(a, i)) != std::string::npos; i += b.size()) s.replace(i, a.size(), b);
    return s;
}
inline std::string unescape(const std::string& s) {
    std::string o;
    for (size_t i = 0; i < s.size(); i++) {
        if (s[i] == '%' && i + 2 < s.size() && isxdigit((unsigned char)s[i + 1]) && isxdigit((unsigned char)s[i + 2])) {
            o += (char)strtol(s.substr(i + 1, 2).c_str(), nullptr, 16); i += 2;
        } else o += s[i];
    }
    return o;
}
inline std::vector<std::string> split(const std::string& s, char c) {
    std::vector<std::string> v; std::string cur;
    for (char x : s) { if (x == c) { if (!cur.empty()) v.push_back(cur); cur.clear(); } else cur += x; }
    if (!cur.empty()) v.push_back(cur);
    return v;
}
inline std::string titleOf(const std::string& slug, const char* fallback) {
    std::string out;
    for (auto& w : split(swapAll(unescape(slug), "-", " "), ' ')) out += (out.empty() ? "" : " ") + w;
    return out.empty() ? fallback : out;
}
inline const char* kindLabel(const std::string& k) {
    if (k == "design" || k == "file" || k == "proto") return "Figma Design";
    if (k == "board") return "FigJam";
    if (k == "slides" || k == "deck") return "Figma Slides";
    if (k == "make") return "Figma Make";
    if (k == "buzz") return "Figma Buzz";
    if (k == "site") return "Figma Sites";
    if (k == "spec") return "Figma";
    return nullptr;
}

inline bool convert(const std::string& item, Link& out) {
    std::string raw = item.substr(0, item.find("__;")), low = lower(raw), rest;   // urldefense bọc link giữa hai dấu __
    size_t em = low.find("figma.com/embed?");   // link nhúng (Notion, Jira...): link thật nằm trong tham số url
    if (em != std::string::npos) {
        for (auto& p : split(raw.substr(em + 16), '&')) if (starts(p, "url=")) { std::string in = unescape(p.substr(4)); return lower(in).find("figma.com/embed") == std::string::npos && convert(in, out); }
        return false;
    }
    size_t a = low.find("figma.com/");
    if (a != std::string::npos) rest = raw.substr(a + 10);
    else if ((a = low.find("figma://")) != std::string::npos) rest = raw.substr(a + 8);
    else return false;
    size_t h = rest.find('#'); if (h != std::string::npos) rest = rest.substr(0, h);
    std::string query; size_t q = rest.find('?');
    if (q != std::string::npos) { query = rest.substr(q + 1); rest = rest.substr(0, q); }
    auto path = split(rest, '/');
    if (path.size() < 2) return false;
    std::string kind = lower(path[0]);
    std::string joined; for (auto& p : path) joined += (joined.empty() ? "" : "/") + p;
    if (kind == "community") {
        if (path.size() < 3) return false;
        // App desktop mở thẳng được trang của file Community, tạo bản sao ngay trong app
        if (lower(path[1]) == "file") { out = { "figma://" + joined, titleOf(path.size() > 3 ? path[3] : "", "Trang Community"), "Community", false }; return true; }
        out = { "https://www.figma.com/" + joined + (query.empty() ? "" : "?" + query), titleOf(path.size() > 3 ? path[3] : "", "Trang Community"), "Community", true };
        return true;
    }
    const char* label = kindLabel(kind);
    if (!label) return false;
    bool proto = kind == "proto";   // app desktop không mở prototype: mở file gốc, đúng frame
    if (proto) joined = "design" + joined.substr(path[0].size());
    std::string keep;
    for (auto& item : split(query, '&')) {
        std::string name = item.substr(0, item.find('='));
        if (starts(name, "desktop-") || name == "embed-host" || name == "embed_host" || (proto && name != "node-id")) continue;
        keep += (keep.empty() ? "" : "&") + item;
    }
    out = { "figma://" + joined + (keep.empty() ? "" : "?" + keep), titleOf(path.size() > 2 ? path.back() : "", "File Figma"), label, false };
    return true;
}

inline std::vector<std::string> findLinks(const std::string& t) {
    std::vector<std::string> v; std::string low = lower(t);
    for (size_t i = 0; i < low.size();) {
        size_t a = low.find("figma.com/", i), b = low.find("figma://", i), s = std::min(a, b);
        if (s == std::string::npos) break;
        size_t start = s;
        if (s == a) {
            for (const char* p : { "www.", "embed.", "https://", "http://" }) {
                size_t n = std::char_traits<char>::length(p);
                if (start >= n && low.compare(start - n, n, p) == 0) start -= n;
            }
        }
        size_t end = t.find_first_of(" \t\r\n\"'<>()[]", s); if (end == std::string::npos) end = t.size();
        i = end;
        if (start > 0) { unsigned char c = t[start - 1]; if (isalnum(c) || c == '_' || c == '.' || c == '-' || c >= 128) { i = s + 8; continue; } }
        std::string one = t.substr(start, end - start);
        while (!one.empty() && std::string(".,;:!").find(one.back()) != std::string::npos) one.pop_back();
        v.push_back(one);
    }
    return v;
}

inline Found parse(const std::string& raw, std::vector<Link>& out) {
    out.clear();
    std::string t = swapAll(swapAll(raw, "&amp;", "&"), "__http", " http");
    auto v = findLinks(t);
    // Mở từng phần giữa các dấu & để tham số của trang bọc không dính vào link
    if (v.empty()) for (auto& part : split(t, '&')) for (auto& s : findLinks(unescape(part))) v.push_back(s);
    if (v.empty()) return Found::none;
    for (auto& s : v) {
        Link l; if (!convert(s, l)) continue;
        bool dup = false; for (auto& o : out) dup |= o.url == l.url;
        if (!dup) out.push_back(l);
    }
    return out.empty() ? Found::unsupported : Found::links;
}

inline std::string hostOf(const std::string& url) {
    size_t a = url.find("://"); if (a == std::string::npos) return "";
    size_t b = url.find_first_of("/?#", a + 3);
    std::string h = lower(url.substr(a + 3, b == std::string::npos ? b : b - a - 3));
    size_t at = h.rfind('@'); if (at != std::string::npos) h = h.substr(at + 1);
    return h.substr(0, h.find(':'));
}
inline bool hosted(const std::string& url, const std::string& d) {
    std::string h = hostOf(url);
    return h == d || (h.size() > d.size() && h.compare(h.size() - d.size() - 1, d.size() + 1, "." + d) == 0);
}
inline bool fileOnWeb(std::string url, Link& out) {
    if (url.find("://") == std::string::npos) url = "https://" + url;
    if (!hosted(url, "figma.com")) return false;
    size_t s = url.find('/', url.find("://") + 3);
    if (s == std::string::npos || starts(lower(url.substr(s)), "/proto/")) return false;
    Link l; if (!convert(url, l) || l.kind == "Community") return false;
    out = l; return true;
}
inline bool bouncedByFigma(const std::string& url) { return url.find("desktop-link-click-timestamp=") != std::string::npos; }
inline bool communityPage(std::string url) {
    if (url.find("://") == std::string::npos) url = "https://" + url;
    size_t s = url.find('/', url.find("://") + 3);
    return hosted(url, "figma.com") && s != std::string::npos && starts(lower(url.substr(s)), "/community/");
}
// Cùng luật với TabWatch trong Links.swift: vừa xem trang Community rồi hiện bản sao "(Community)" mới thì nhảy thẳng.
struct TabWatch {
    enum Step { nothing, ask, jump };
    std::string current, waiting; double communityAt = -1e9, waitSince = 0; std::map<std::string, double> seen;
    void mark(const std::string& k, double now) { current = k; seen[k] = now; waiting.clear(); }
    void retry(const std::string& k) { seen.erase(k); current.clear(); }
    Step step(const std::string& url, double now, Link& l) {
        if (url.empty() || !fileOnWeb(url, l)) { current.clear(); if (!url.empty() && communityPage(url)) communityAt = now; return nothing; }
        std::string k = l.key(); if (k == current) return nothing;
        auto it = seen.find(k); bool known = it != seen.end(); double before = known ? it->second : 0;
        if (!known && now - communityAt < 120) {
            std::string p = l.url.substr(0, l.url.find('?')); size_t a = p.find("://"), b = p.find('/', a + 3), c = b == std::string::npos ? b : p.find('/', b + 1);
            if (c == std::string::npos || c + 1 >= p.size()) { if (waiting != k) { waiting = k; waitSince = now; } if (now - waitSince < 5) return nothing; }
            else if (lower(p.substr(p.rfind('/'))).find("community") != std::string::npos || l.url.find("is-community-duplicate=1") != std::string::npos) { mark(k, now); communityAt = -1e9; return jump; }
        }
        mark(k, now); return known && now - before < 300 ? nothing : ask;
    }
    static bool test() {
        const char *page = "figma.com/community/file/1/icons", *copy = "figma.com/design/K/Icons--Community-?node-id=0-1", *own = "https://www.figma.com/design/M/App";
        auto run = [](std::vector<std::pair<double, const char*>> v) { TabWatch w; std::string o; Link l; for (auto& s : v) o += "-?!"[w.step(s.second, s.first, l)]; return o; };
        bool ok = run({ {0,page},{1,copy},{2,copy} }) == "-!-" && run({ {0,page},{1,"figma.com/design/K"},{2,copy} }) == "--!" && run({ {0,page},{1,own} }) == "-?"
            && run({ {0,copy},{1,page},{2,copy} }) == "?--" && run({ {0,page},{200,copy} }) == "-?" && run({ {0,own},{1,page},{2,own},{400,page},{401,own} }) == "?---?";
        printf(ok ? "Kiem tra ban sao Community: dat\n" : "Kiem tra ban sao Community: co loi\n"); return ok;
    }
};
// Link rút gọn: cùng danh sách với ShortLinks.swift. Chỉ gọi tới các dịch vụ này.
inline bool isShort(const std::string& url) {
    if (!starts(lower(url), "http://") && !starts(lower(url), "https://")) return false;
    std::string h = hostOf(url); if (starts(h, "www.")) h = h.substr(4);
    size_t s = url.find('/', url.find("://") + 3); if (s == std::string::npos || s + 1 >= url.size()) return false;
    for (const char* d : { "bit.ly", "bitly.com", "j.mp", "tinyurl.com", "t.co", "lnkd.in", "rebrand.ly", "cutt.ly", "is.gd", "v.gd",
        "ow.ly", "buff.ly", "shorturl.at", "rb.gy", "t.ly", "tiny.cc", "dub.sh", "s.id", "bom.so", "by.com.vn",
        "goo.gl", "gg.gg", "short.gy", "shorten.asia", "fb.me", "figma.fun",
#ifdef SHORT_TEST
        SHORT_TEST,
#endif
        }) if (h == d) return true;
    return false;
}
inline std::string onlyShort(std::string t) {
    size_t a = t.find_first_not_of(" \t\r\n"); if (a == std::string::npos) return ""; t = t.substr(a, t.find_last_not_of(" \t\r\n") - a + 1);
    if (t.size() > 300 || t.find_first_of(" \t\r\n") != std::string::npos) return "";
    if (t.find("://") == std::string::npos) t = "https://" + t;
    return isShort(t) ? t : "";
}
// Link vừa được bấm ở app khác: là file Figma thì nhận, còn lại để trình duyệt lo.
inline bool clicked(const std::string& url, Link& out) {
    if (communityPage(url)) return convert(url, out) && !out.web;
    if (hosted(url, "figma.com")) return fileOnWeb(url, out);
    if (starts(hostOf(url), "accounts.")) return false;
    bool wrapped = false;
    for (const char* d : { "larksuite.com", "larkoffice.com", "feishu.cn", "google.com", "slack-redir.net", "safelinks.protection.outlook.com",
        "l.facebook.com", "lm.facebook.com", "l.messenger.com", "l.instagram.com", "l.threads.com", "linkedin.com",
        "youtube.com", "statics.teams.cdn.office.net", "teams.microsoft.com", "urldefense.com", "out.reddit.com", "notion.so" }) wrapped |= hosted(url, d);
    std::string low = lower(url);
    if (!wrapped || low.find("figma.com%2fproto") != std::string::npos || low.find("figma.com/proto") != std::string::npos) return false;
    std::vector<Link> v;
    if (parse(url, v) != Found::links || v[0].web) return false;
    out = v[0]; return true;
}

inline bool linkTests() {
    struct C { const char* in; std::vector<std::string> want; int found; };
    std::vector<C> cs = {
        { "https://www.figma.com/design/AbC123/My-File?node-id=1-2&t=xyz", { "figma://design/AbC123/My-File?node-id=1-2&t=xyz" }, 2 },
        { "figma.com/file/K/Old", { "figma://file/K/Old" }, 2 },
        { "Xem gi\xC3\xBAp m\xC3\xACnh: https://www.figma.com/board/K/Jam. C\xE1\xBA\xA3m \xC6\xA1n", { "figma://board/K/Jam" }, 2 },
        { "https://figma.com/proto/K/App?page-id=0%3A1&node-id=96-22&scaling=min-zoom", { "figma://design/K/App?node-id=96-22" }, 2 },
        { "https://www.figma.com/design/K/A?node-id=1-2&desktop-ul-exp-bucket=3", { "figma://design/K/A?node-id=1-2" }, 2 },
        { "https://www.figma.com/design/K/branch/B/Name?node-id=3-4", { "figma://design/K/branch/B/Name?node-id=3-4" }, 2 },
        { "https://www.google.com/url?q=https%3A%2F%2Fwww.figma.com%2Fdesign%2FK%2FDoc", { "figma://design/K/Doc" }, 2 },
        { "<a href=\"https://www.figma.com/design/K/A?node-id=1-2&amp;m=dev\">x</a>", { "figma://design/K/A?node-id=1-2&m=dev" }, 2 },
        { "figma://design/K/A?node-id=1-2", { "figma://design/K/A?node-id=1-2" }, 2 },
        { "https://www.figma.com/design/K/%E1%BB%A8ng-d%E1%BB%A5ng", { "figma://design/K/%E1%BB%A8ng-d%E1%BB%A5ng" }, 2 },
        { "https://www.figma.com/design/A/1\nhttps://www.figma.com/design/B/2\nhttps://www.figma.com/design/A/1", { "figma://design/A/1", "figma://design/B/2" }, 2 },
        { "https://www.figma.com/community/file/123/activity-widget", { "figma://community/file/123/activity-widget" }, 2 },
        { "https://www.figma.com/community/plugin/5/tool", { "https://www.figma.com/community/plugin/5/tool" }, 2 },
        { "https://www.figma.com/files/team/1", {}, 1 }, { "https://evil-figma.com/design/K/A", {}, 0 },
        { "https://figma.com.evil.io/design/K/A", {}, 0 }, { "https://dribbble.com/shots", {}, 0 },
    };
    std::vector<std::pair<const char*, const char*>> ck = {
        { "https://www.figma.com/design/K/app_mau_ios?node-id=1-2", "figma://design/K/app_mau_ios?node-id=1-2" },
        { "https://www.figma.com/board/K/Jam", "figma://board/K/Jam" }, { "https://www.figma.com/proto/K/App?node-id=1-2", "" },
        { "https://www.figma.com/community/file/1/a", "figma://community/file/1/a" }, { "https://www.figma.com/community/plugin/5/tool", "" }, { "https://www.figma.com/login?redirect=https%3A%2F%2Fwww.figma.com%2Fdesign%2FK%2FA", "" },
        { "https://accounts.google.com/o?continue=https%3A%2F%2Fwww.figma.com%2Fdesign%2FK%2FA", "" },
        { "https://security.larksuite.com/link/safety?target=https%3A%2F%2Fwww.figma.com%2Fdesign%2FK%2FA%3Fnode-id%3D1-2", "figma://design/K/A?node-id=1-2" },
        { "https://security.larksuite.com/link/safety?target=https%3A%2F%2Fwww.figma.com%2Fcommunity%2Ffile%2F1%2Fa&lang=vi-VN&scene=messenger&logParams=%7B%22a%22%7D", "figma://community/file/1/a" },
        { "https://www.figma.com/design/K/A?node-id=1-2&desktop-link-click-timestamp=17", "figma://design/K/A?node-id=1-2" },
        { "https://www.google.com/url?q=https%3A%2F%2Fwww.figma.com%2Fproto%2FK%2FA", "" },
        { "https://l.messenger.com/l.php?u=https%3A%2F%2Fwww.figma.com%2Fboard%2FK%2FA&h=AT0", "figma://board/K/A" },
        { "https://www.linkedin.com/redir/redirect?url=https%3A%2F%2Fwww%2Efigma%2Ecom%2Fdesign%2FK%2FA&urlhash=x", "figma://design/K/A" },
        { "https://urldefense.com/v3/__https://www.figma.com/design/K/A?node-id=1-2__;!!abc$", "figma://design/K/A?node-id=1-2" },
        { "https://embed.figma.com/design/K/A?node-id=1-2&embed-host=notion", "figma://design/K/A?node-id=1-2" },
        { "https://www.figma.com/embed?embed_host=notion&url=https%3A%2F%2Fwww.figma.com%2Fdesign%2FK%2FA%3Fnode-id%3D1-2", "figma://design/K/A?node-id=1-2" },
        { "https://www.linkedin.com/in/someone", "" },
        { "https://blog.vidu.com/?u=https://www.figma.com/design/K/A", "" }, { "https://notfigma.com/design/K/A", "" },
    };
    int ok = 0, n = (int)(cs.size() + ck.size());
    for (auto& c : cs) {
        std::vector<Link> v; int f = (int)parse(c.in, v); bool good = f == c.found && v.size() == c.want.size();
        for (size_t i = 0; good && i < v.size(); i++) good = v[i].url == c.want[i];
        if (good) ok++; else printf("SAI: %s\n  %d %s\n", c.in, f, v.empty() ? "" : v[0].url.c_str());
    }
    for (auto& c : ck) {
        Link l; std::string got = clicked(c.first, l) ? l.url : "";
        if (got == c.second) ok++; else printf("SAI khi bam: %s\n  %s\n", c.first, got.c_str());
    }
    Link l; convert("https://www.figma.com/design/KEY9/a?x=1", l); n++; if (l.key() == "KEY9") ok++; else printf("SAI key %s\n", l.key().c_str());
    printf("Kiem tra link: dat %d/%d\n", ok, n);
    return ok == n;
}
