// Giọt kính tự vẽ: bẻ cong và làm mờ ảnh nền phía sau, viền sáng, màu lan từ điểm bấm.
// Tọa độ tính theo điểm (pt), gốc ở mép trên giữa vùng vẽ bên trái; nhân với scale khi ra pixel.
#pragma once
#include <windows.h>
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <functional>
#include <string>
#include <thread>
#include <vector>

inline float len(float a, float b) { return sqrtf(a * a + b * b); }
struct V3 { float r, g, b; };
inline V3 mix(V3 a, V3 b, float t) { return { a.r + (b.r - a.r) * t, a.g + (b.g - a.g) * t, a.b + (b.b - a.b) * t }; }
inline float mixf(float a, float b, float t) { return a + (b - a) * t; }
inline float sat(float x) { return x < 0 ? 0 : x > 1 ? 1 : x; }
inline float smooth(float a, float b, float x) { float t = sat((x - a) / (b - a)); return t * t * (3 - 2 * t); }
const V3 LIME{ .80f, 1.f, .32f }, CORAL{ 1.f, .45f, .33f }, INK{ .08f, .09f, .05f }, WHITE{ 1, 1, 1 };

struct Rect { float x, y, w, h; bool has(float px, float py) const { return px >= x && py >= y && px <= x + w && py <= y + h; } };

// Một lớp nội dung (chữ, icon, nút), màu đã nhân alpha.
struct Layer {
    int w = 0, h = 0; float s = 1; std::vector<float> px;
    struct Hit { Rect r; int id; }; std::vector<Hit> hits;
    void init(float pw, float ph, float scale) { s = scale; w = (int)ceil(pw * s); h = (int)ceil(ph * s); px.assign((size_t)w * h * 4, 0.f); hits.clear(); }
    void put(int x, int y, V3 c, float a) {
        if (x < 0 || y < 0 || x >= w || y >= h || a <= 0) return;
        float* p = &px[((size_t)y * w + x) * 4]; float k = 1 - a;
        p[0] = c.r * a + p[0] * k; p[1] = c.g * a + p[1] * k; p[2] = c.b * a + p[2] * k; p[3] = a + p[3] * k;
    }
    template <class F> void shape(Rect b, V3 c, float a, F dist) {
        int x0 = (int)floor((b.x - 2) * s), x1 = (int)ceil((b.x + b.w + 2) * s), y0 = (int)floor((b.y - 2) * s), y1 = (int)ceil((b.y + b.h + 2) * s);
        for (int y = y0; y < y1; y++) for (int x = x0; x < x1; x++) put(x, y, c, a * sat(.5f - dist((x + .5f) / s, (y + .5f) / s) * s));
    }
    void box(Rect b, float r, V3 c, float a) {
        float cx = b.x + b.w / 2, cy = b.y + b.h / 2, hx = b.w / 2 - r, hy = b.h / 2 - r;
        shape(b, c, a, [=](float x, float y) { float qx = fabsf(x - cx) - hx, qy = fabsf(y - cy) - hy; return len(std::max(qx, 0.f), std::max(qy, 0.f)) + std::min(std::max(qx, qy), 0.f) - r; });
    }
    void path(const std::vector<std::vector<POINTFLOAT>>& lines, float ox, float oy, float k, float width, V3 c, float a) {
        Rect b{ ox - 2, oy - 2, 24 * k + 4, 24 * k + 4 };
        shape(b, c, a, [&](float x, float y) {
            float best = 1e9f;
            for (auto& l : lines) for (size_t i = 0; i + 1 < l.size(); i++) {
                float ax = ox + l[i].x * k, ay = oy + l[i].y * k, dx = (l[i + 1].x - l[i].x) * k, dy = (l[i + 1].y - l[i].y) * k;
                float t = sat(((x - ax) * dx + (y - ay) * dy) / std::max(dx * dx + dy * dy, 1e-6f));
                best = std::min(best, hypotf(x - ax - dx * t, y - ay - dy * t));
            }
            return best - width / 2;
        });
    }
    // Chữ vẽ bằng GDI rồi lấy độ sáng làm alpha.
    float text(const std::wstring& t, Rect r, float size, int weight, V3 c, float a, UINT flags = DT_SINGLELINE | DT_END_ELLIPSIS) {
        int W = std::max(1, (int)(r.w * s)), H = std::max(1, (int)(r.h * s));
        BITMAPINFO bi{}; bi.bmiHeader = { sizeof(BITMAPINFOHEADER), W, -H, 1, 32, BI_RGB };
        void* bits; HDC dc = CreateCompatibleDC(nullptr); HBITMAP bm = CreateDIBSection(dc, &bi, DIB_RGB_COLORS, &bits, nullptr, 0);
        HGDIOBJ ob = SelectObject(dc, bm);
        HFONT f = CreateFontW(-(int)lroundf(size * s), 0, 0, 0, weight, 0, 0, 0, DEFAULT_CHARSET, 0, 0, ANTIALIASED_QUALITY, 0, L"Segoe UI");
        HGDIOBJ of = SelectObject(dc, f); SetBkMode(dc, TRANSPARENT); SetTextColor(dc, RGB(255, 255, 255));
        RECT rc{ 0, 0, W, H }; RECT m = rc; DrawTextW(dc, t.c_str(), -1, &m, flags | DT_CALCRECT | DT_NOPREFIX); DrawTextW(dc, t.c_str(), -1, &rc, flags | DT_NOPREFIX); GdiFlush();
        int ox = (int)lroundf(r.x * s), oy = (int)lroundf(r.y * s); uint32_t* p = (uint32_t*)bits;
        for (int y = 0; y < H; y++) for (int x = 0; x < W; x++) { float v = ((p[y * W + x] >> 8) & 255) / 255.f; if (v > 0) put(ox + x, oy + y, c, a * powf(v, .85f)); }
        SelectObject(dc, of); SelectObject(dc, ob); DeleteObject(f); DeleteObject(bm); DeleteDC(dc);
        return std::min((float)(m.right - m.left) / s, r.w);
    }
};

typedef std::vector<std::vector<POINTFLOAT>> Icon;
inline std::vector<POINTFLOAT> arcPts(float cx, float cy, float rx, float ry, float a0 = 0, float a1 = 360) {
    std::vector<POINTFLOAT> v; for (int i = 0; i <= 28; i++) { float a = (a0 + (a1 - a0) * i / 28) * 3.14159265f / 180; v.push_back({ cx + rx * cosf(a), cy + ry * sinf(a) }); } return v;
}
namespace icons {
    inline Icon pen() { return { { { 7, 4 }, { 17, 4 }, { 19, 5 }, { 20, 7 }, { 20, 17 }, { 19, 19 }, { 17, 20 }, { 7, 20 }, { 5, 19 }, { 4, 17 }, { 4, 7 }, { 5, 5 }, { 7, 4 } }, { { 9, 15 }, { 10, 11.5f }, { 14.5f, 7 }, { 17, 9.5f }, { 12.5f, 14 }, { 9, 15 } } }; }
    inline Icon board() { return { { { 4, 5 }, { 11, 5 }, { 11, 12 }, { 4, 12 }, { 4, 5 } }, arcPts(16.5f, 16, 4, 4), { { 13.5f, 8.5f }, { 16.5f, 8.5f }, { 16.5f, 10 } } }; }
    inline Icon globe() { return { arcPts(12, 12, 8.5f, 8.5f), arcPts(12, 12, 3.7f, 8.5f), { { 3.5f, 12 }, { 20.5f, 12 } } }; }
    inline Icon down() { return { { { 12, 4 }, { 12, 15 } }, { { 7, 10.5f }, { 12, 15.5f }, { 17, 10.5f } }, { { 5, 20 }, { 19, 20 } } }; }
    inline Icon up() { return { { { 7, 17 }, { 17, 7 } }, { { 9, 7 }, { 17, 7 }, { 17, 15 } } }; }
    inline Icon ok() { return { { { 5, 12.5f }, { 9.7f, 17.2f }, { 19, 7.5f } } }; }
    inline Icon no() { return { { { 12, 5 }, { 12, 13.5f } }, { { 12, 18.6f }, { 12, 18.7f } } }; }
    inline Icon link() {   // hai mắt xích lồng nhau, nghiêng 45 độ
        Icon v; const float c = .7071f;
        for (int e : { -1, 1 }) { auto cap = arcPts(3.2f * e, 0, 3.4f, 3.4f, e < 0 ? 90.f : -90.f, e < 0 ? 270.f : 90.f); std::vector<POINTFLOAT> l{ { 1.2f * -e * .0f + .6f * e, e < 0 ? 3.4f : -3.4f } }; l.insert(l.end(), cap.begin(), cap.end()); l.push_back({ .6f * e, e < 0 ? -3.4f : 3.4f }); for (auto& q : l) { float a = q.x + 2.2f * e, b = q.y; q = { 12 + (a + b) * c, 12 + (b - a) * c }; } v.push_back(l); }
        v.push_back({ { 12 - 2.6f * c, 12 + 2.6f * c }, { 12 + 2.6f * c, 12 - 2.6f * c } }); return v;
    }
}

struct Spring {
    float v, t, d = 0, f, z;
    Spring(float v, float f, float z) : v(v), t(v), f(f), z(z) {}
    void step(float dt, bool calm) { float w = 6.2831853f * f; d += (w * w * (t - v) - 2 * (calm ? 1 : z) * w * d) * dt; v += d * dt; }
    void set(float x) { v = t = x; d = 0; }
    bool rest() const { return fabsf(t - v) < .03f && fabsf(d) < .1f; }
};

class Island {
public:
    enum Mode { hidden, nearby, box, over, offer, done, guide, closing };
    static constexpr float W = 500, H = 400;
    Mode mode = hidden;
    bool calm = false, light = false;
    float scale = 1, left = 0, span = 6, clear = .58f;
    std::function<void()> onHidden, onExpire;
    std::function<void()> snapshot;     // chụp nền ngay trước khi hiện

    Spring x{ 0, 3.4f, .72f }, y{ -12, 3.5f, .62f }, w{ 20, 3.1f, .6f }, h{ 10, 4, .58f }, k{ 26, 4, 1 }, lit{ 0, 3.4f, 1 }, zoom{ 1, 5, .55f }, nw{ 75, 3.6f, .55f }, nh{ 0, 3.6f, .5f };
    float rip = 0, rx = 0, ry = 0, bad = 0;
    Layer face, old; float faceIn = 0, faceDelay = 0, oldOut = 1, fw = 0, fh = 0; bool hasFace = false, ring = false;
    bool dirty = true;

    // ---- ảnh nền ----
    int bw = 0, bh = 0; std::vector<float> sharp, blurA, blurB; int hw_ = 0, hh_ = 0;
    void setBackdrop(const uint32_t* p, int pw, int ph) {
        bw = pw; bh = ph; hw_ = (pw + 1) / 2; hh_ = (ph + 1) / 2; blurA.assign((size_t)hw_ * hh_ * 3, 0.f);
        double lum = 0; int n = 0;
        for (int yy = 0; yy < hh_; yy++) for (int xx = 0; xx < hw_; xx++) {
            float c[3] = {}; int m = 0;
            for (int j = 0; j < 2; j++) for (int i = 0; i < 2; i++) { int X = xx * 2 + i, Y = yy * 2 + j; if (X >= pw || Y >= ph) continue; uint32_t q = p[Y * pw + X]; c[0] += (q >> 16 & 255); c[1] += (q >> 8 & 255); c[2] += (q & 255); m++; }
            float* o = &blurA[((size_t)yy * hw_ + xx) * 3]; for (int i = 0; i < 3; i++) o[i] = c[i] / (255.f * m);
            if (yy * 2 > 10 * scale && yy * 2 < 90 * scale && fabsf(xx * 2 - pw / 2.f) < 190 * scale) { lum += .3 * o[0] + .59 * o[1] + .11 * o[2]; n++; }
        }
        light = n && lum / n > .74;
        sharp = blurA; blurB = blurA;
        for (int i = 0; i < 3; i++) { blur3(blurA, std::max(1, (int)(1.1f * scale))); blur3(blurB, std::max(1, (int)(2.6f * scale))); }
    }

    // ---- kịch bản ----
    void at(float s, std::function<void()> f) { queue.push_back({ clock + s, std::move(f) }); }
    void pose(float pw, float ph) { x.t = 0; w.t = pw / 2; h.t = ph / 2; y.t = 14 + ph / 2; }
    bool wake() {
        queue.clear(); bool fresh = mode == hidden || mode == closing;
        if (mode == hidden) { if (snapshot) snapshot(); x.set(0); y.set(-14); w.set(20); h.set(10); lit.set(0); zoom.set(1); nh.set(0); nw.set(75); rip = 0; hasFace = false; oldOut = 1; }
        dirty = true; return fresh;
    }
    void open(float pw, float ph, bool fresh) {
        if (fresh) {
            nh.t = 12; nw.t = 84; k.set(34); w.t = 26; h.t = 17; y.t = 24;
            at(.13f, [=] { pose(pw, ph); nh.t = 0; nw.t = 75; }); at(.27f, [=] { k.t = 5; });
        } else { pose(pw, ph); nh.t = 0; nw.t = 75; k.t = 5; }
    }
    void show(Layer l, float pw, float ph, float delay) { dropFace(); face = std::move(l); fw = pw; fh = ph; hasFace = true; faceIn = 0; faceDelay = calm ? 0 : delay; dirty = true; }
    void dropFace() { if (hasFace) { old = face; ofw = fw; ofh = fh; oldFrom = faceIn; oldOut = 0; hasFace = false; } }
    void doOffer(Layer l, float pw, float ph, float seconds, bool withRing, bool first) { mode = offer; lit.t = 0; zoom.t = 1; left = span = seconds; ring = withRing; open(pw, ph, first); show(std::move(l), pw, ph, first ? .24f : .06f); }
    void doGuide(Layer l, float pw, float ph, bool first) { mode = guide; lit.t = 0; zoom.t = 1; ring = false; open(pw, ph, first); show(std::move(l), pw, ph, first ? .26f : .1f); }
    void doNear() { mode = nearby; ring = false; dropFace(); nh.t = 9; nw.t = 86; k.set(34); w.t = 34; h.t = 15; y.t = 15; x.t = 0; lit.t = 0; zoom.t = 1; }
    void doBox(Layer l) { mode = box; lit.t = 0; zoom.t = 1; bad = 0; open(330, 92, false); show(std::move(l), 330, 92, .12f); }
    void doLight(bool on, Layer l, float px, float py) { mode = on ? over : box; if (on) { rx = px; ry = py; } lit.t = on ? 1 : 0; zoom.t = on ? 1.03f : 1; bad = 0; show(std::move(l), 330, 92, 0); }
    void doDone(Layer l, bool good, bool first, float px, float py) {
        mode = done; ring = false; open(310, 68, first); bad = good ? 0 : 1;
        rx = px < -1e5f ? W / 2 : px; ry = px < -1e5f ? 48 : py; lit.t = 1; rip = .001f; zoom.t = 1; if (!first) zoom.d = -1.6f;
        show(std::move(l), 310, 68, first ? .22f : .05f);
        if (!good && !calm) at(first ? .35f : .12f, [=] { shakeT = 0; });
        at(good ? (first ? 1.5f : 1.15f) : 2.3f, [=] { close(); });
    }
    void close() {
        if (mode == hidden || mode == closing) return;
        mode = closing; queue.clear(); dropFace(); k.t = 34; zoom.t = 1; ring = false;
        at(.07f, [=] { w.t = 24; h.t = 15; x.t = 0; y.t = 18; }); at(.16f, [=] { lit.t = 0; });
        at(.2f, [=] { y.t = -16; h.t = 9; nh.t = 9; nw.t = 80; }); at(.33f, [=] { nh.t = -4; });
        at(.6f, [=] { mode = hidden; if (onHidden) onHidden(); });
    }
    void follow(float px, float py) {   // giọt nghiêng về phía con trỏ
        if (mode != nearby) return;
        float dx = px - W / 2, far_ = hypotf(dx * .75f, py), pull = std::max(0.f, 1 - far_ / 420);
        x.t = dx * .16f * pull; y.t = 15 + 22 * pull; h.t = 15 + 7 * pull; w.t = 34 + 22 * pull;
    }
    Rect drop() const { float a = std::max(8.f, w.v) * zoom.v, b = std::max(6.f, h.v) * zoom.v; return { W / 2 + x.v - a, y.v - b, a * 2, b * 2 }; }
    int hit(float px, float py) const {
        if (!hasFace || faceIn < .5f) return 0;
        float ox = W / 2 + x.v - fw / 2, oy = y.v - fh / 2;
        for (auto& i : face.hits) if (i.r.has(px - ox, py - oy)) return i.id;
        return 0;
    }
    bool resting() const { return x.rest() && y.rest() && w.rest() && h.rest() && k.rest() && lit.rest() && zoom.rest() && nw.rest() && nh.rest() && rip == 0 && shakeT >= 1 && oldOut >= 1 && (!hasFace || faceIn >= 1) && queue.empty(); }

    bool tick(float dt, bool hover, bool pressed) {
        clock += dt;
        for (size_t i = 0; i < queue.size();) if (queue[i].first <= clock) { auto f = std::move(queue[i].second); queue.erase(queue.begin() + i); f(); i = 0; } else i++;
        if (mode == hidden) return false;
        if (mode == offer) {
            zoom.t = pressed ? .965f : hover ? 1.025f : 1; if (!hover) left -= dt;
            if (left <= 0) { if (onExpire) onExpire(); if (mode == offer) close(); }
        }
        for (int i = 0; i < 4; i++) for (Spring* s : { &x, &y, &w, &h, &k, &lit, &zoom, &nw, &nh }) s->step(dt / 4, calm);
        if (rip > 0) { rip += dt / .7f; if (rip >= 1) rip = 0; }
        if (shakeT < 1) shakeT = std::min(1.f, shakeT + dt / .34f);
        if (oldOut < 1) oldOut = std::min(1.f, oldOut + dt / .18f);
        if (hasFace) { if (faceDelay > 0) faceDelay -= dt; else if (faceIn < 1) faceIn = std::min(1.f, faceIn + dt / .24f); }
        return true;
    }

    // ---- vẽ ----  out: BGRA nhân alpha, cỡ bw x bh
    void render(uint32_t* out) {
        std::fill(out, out + (size_t)bw * bh, 0u);
        if (mode == hidden) return;
        Rect d = drop(); float m = 52, x0 = std::min(d.x, W / 2 - nw.v) - m, x1 = std::max(d.x + d.w, W / 2 + nw.v) + m, y1 = std::max(d.y + d.h + m, nh.v + 20);
        int X0 = std::max(0, (int)(x0 * scale)), X1 = std::min(bw, (int)(x1 * scale)), Y1 = std::min(bh, (int)(y1 * scale));
        Layer a, b; const Layer *fa = nullptr, *fb = nullptr;
        float ea = 1 - (1 - faceIn) * (1 - faceIn);
        if (hasFace && faceIn > 0) { if (faceIn < 1 && !calm) { a = face; soften(a, (1 - ea) * 5); fa = &a; } else fa = &face; }
        if (oldOut < 1 && old.w) { b = old; if (!calm) soften(b, oldOut * 5); fb = &b; }
        int n = std::max(1, std::min(6, (int)std::thread::hardware_concurrency())); std::vector<std::thread> ts;
        auto job = [&](int s0, int s1) { for (int Y = s0; Y < s1; Y++) row(out + (size_t)Y * bw, Y, X0, X1, fa, ea, fb, (1 - oldOut) * oldFrom, d); };
        for (int i = 1; i < n; i++) ts.emplace_back(job, Y1 * i / n, Y1 * (i + 1) / n);
        job(0, Y1 / n); for (auto& t : ts) t.join();
    }

private:
    float clock = 0, shakeT = 1, ofw = 0, ofh = 0, oldFrom = 1;
    std::vector<std::pair<float, std::function<void()>>> queue;

    void blur3(std::vector<float>& p, int r) {
        std::vector<float> t(p.size()); float k = 1.f / (2 * r + 1);
        auto pass = [&](const std::vector<float>& in, std::vector<float>& o, int n, int lines, size_t step, size_t ls) {
            for (int l = 0; l < lines; l++) for (int c = 0; c < 3; c++) {
                const float* q = &in[l * ls + c]; float* w_ = &o[l * ls + c]; float s = 0;
                for (int i = -r; i <= r; i++) s += q[std::clamp(i, 0, n - 1) * step];
                for (int i = 0; i < n; i++) { w_[i * step] = s * k; s += q[std::min(i + r + 1, n - 1) * step] - q[std::max(i - r, 0) * step]; }
            }
        };
        pass(p, t, hw_, hh_, 3, (size_t)hw_ * 3); pass(t, p, hh_, hw_, (size_t)hw_ * 3, 3);
    }
    static void soften(Layer& l, float pt) {
        int r = (int)lroundf(pt * l.s); if (r < 1) return; float k = 1.f / (2 * r + 1);
        std::vector<float> t(l.px.size());
        for (int pass = 0; pass < 2; pass++) {
            for (int y = 0; y < l.h; y++) for (int c = 0; c < 4; c++) { float s = 0; auto g = [&](int x) { return x < 0 || x >= l.w ? 0.f : l.px[((size_t)y * l.w + x) * 4 + c]; }; for (int i = -r; i <= r; i++) s += g(i); for (int x = 0; x < l.w; x++) { t[((size_t)y * l.w + x) * 4 + c] = s * k; s += g(x + r + 1) - g(x - r); } }
            for (int x = 0; x < l.w; x++) for (int c = 0; c < 4; c++) { float s = 0; auto g = [&](int y) { return y < 0 || y >= l.h ? 0.f : t[((size_t)y * l.w + x) * 4 + c]; }; for (int i = -r; i <= r; i++) s += g(i); for (int y = 0; y < l.h; y++) { l.px[((size_t)y * l.w + x) * 4 + c] = s * k; s += g(y + r + 1) - g(y - r); } }
        }
    }
    static float rbox(float px, float py, float bx, float by, float r) { float qx = fabsf(px) - bx + r, qy = fabsf(py) - by + r; return len(std::max(qx, 0.f), std::max(qy, 0.f)) + std::min(std::max(qx, qy), 0.f) - r; }
    static float smin(float a, float b, float k) { float h = std::max(k - fabsf(a - b), 0.f) / k; return std::min(a, b) - h * h * k * .25f; }
    float dn(float px, float py) const { return nh.v < .6f ? 999.f : rbox(px - W / 2, py - (nh.v * .5f - 20), nw.v, nh.v * .5f + 20, 11); }
    float dp(float px, float py, const Rect& d) const { float a = d.w / 2, b = d.h / 2; return rbox(px - d.x - a, py - d.y - b, a, b, std::min({ 34.f, a, b })); }
    float map(float px, float py, const Rect& d) const { return smin(smin(dn(px, py), dp(px, py, d), std::max(1.f, k.v)), py + 3, 9); }
    V3 tap(const std::vector<float>& p, float px, float py) const {
        float fx = std::clamp(px * scale / 2 - .5f, 0.f, hw_ - 1.001f), fy = std::clamp(py * scale / 2 - .5f, 0.f, hh_ - 1.001f); int ix = (int)fx, iy = (int)fy; fx -= ix; fy -= iy;
        const float* a = &p[((size_t)iy * hw_ + ix) * 3], *b = a + 3, *c = a + (size_t)hw_ * 3, *e = c + 3; float o[3];
        for (int i = 0; i < 3; i++) o[i] = (a[i] * (1 - fx) + b[i] * fx) * (1 - fy) + (c[i] * (1 - fx) + e[i] * fx) * fy;
        return { o[0], o[1], o[2] };
    }
    static void over_(V3& g, const Layer* l, float u, float v, float alpha) {
        if (!l || alpha <= 0) return; u = u * l->s - .5f; v = v * l->s - .5f; int ix = (int)floorf(u), iy = (int)floorf(v); if (ix < -1 || iy < -1 || ix >= l->w || iy >= l->h) return;
        float fx = u - ix, fy = v - iy, o[4] = {};
        for (int j = 0; j < 2; j++) for (int i = 0; i < 2; i++) { int X = ix + i, Y = iy + j; if (X < 0 || Y < 0 || X >= l->w || Y >= l->h) continue; float q = (i ? fx : 1 - fx) * (j ? fy : 1 - fy); if (q == 0) continue; const float* p = &l->px[((size_t)Y * l->w + X) * 4]; for (int c = 0; c < 4; c++) o[c] += p[c] * q; }
        float k = 1 - o[3] * alpha; g = { g.r * k + o[0] * alpha, g.g * k + o[1] * alpha, g.b * k + o[2] * alpha };
    }
    static uint32_t pack(V3 c, float a) { auto q = [&](float v) { return (uint32_t)(sat(v) * a * 255 + .5f); }; return (uint32_t)(a * 255 + .5f) << 24 | q(c.r) << 16 | q(c.g) << 8 | q(c.b); }

    void row(uint32_t* o, int Y, int X0, int X1, const Layer* fa, float aa, const Layer* fb, float ab, const Rect& R) const {
        float py = (Y + .5f) / scale, shake = shakeT < 1 ? sinf(shakeT * 19) * 7 * (1 - shakeT) : 0;
        float cx = W / 2 + x.v, cy = y.v, lt = light ? 1.f : 0.f;
        for (int X = X0; X < X1; X++) {
            float px = (X + .5f) / scale, d = map(px, py, R);
            float sh = d > -3 ? std::max(0.f, dp(px, py - 10, R)) : 0, sa = d > -3 && sh < 50 ? mixf(.26f, .15f, lt) * expf(-sh * sh / 520) : 0;
            float edge = 1 / scale * .6f;
            if (d > edge) { if (sa > .004f) o[X] = pack({ 0, 0, 0 }, sa); continue; }
            float nx = 0, ny = 0; if (d > -24) { float e = .8f; nx = map(px + e, py, R) - map(px - e, py, R); ny = map(px, py + e, R) - map(px, py - e, R); float q = std::max(sqrtf(nx * nx + ny * ny), .001f); nx /= q; ny /= q; }
            float t = sat(-d / 24), c = (1 - t) * (1 - t) * sqrtf(1 - t), s = c * 64, a = dn(px, py);
            auto soft = [&](float k_) { V3 u = tap(blurA, px - nx * s * k_, py - ny * s * k_), v = tap(blurB, px - nx * s * k_, py - ny * s * k_); return mix(u, v, .35f + .65f * t); };
            V3 g = soft(1); if (s > 1) { g.r = soft(1.1f).r; g.b = soft(.9f).b; }
            float lum = .3f * g.r + .59f * g.g + .11f * g.b; g = mix({ lum, lum, lum }, g, 1.28f);
            if (light) g = mix(g, WHITE, mixf(.8f, .3f, clear)); else g = mix(g, { .03f, .03f, .05f }, mixf(.62f, .14f, clear) + .2f * smooth(.35f, .9f, lum));
            float top = .05f * (1 - sat((py - R.y) / R.h)); g = { g.r + top, g.g + top, g.b + top };
            V3 acc = bad > .5f ? CORAL : LIME; float far_ = hypotf(px - rx, py - ry), full = R.w / 2 + 70;
            float fill = sat(lit.v) * smooth(0, 26, sat(lit.v) * 1.3f * full - far_); g = mix(g, acc, sat(fill) * .95f);
            if (rip > 0) { float z = (far_ - rip * 330) / 26, wv = expf(-z * z) * (1 - rip) * .35f; g = { g.r + wv, g.g + wv, g.b + wv }; }
            float li = nx * -.552f + ny * -.834f, wet = smooth(0, 14, a), rim = smooth(-2.1f, -.5f, d);
            float hi = rim <= 0 ? 0 : wet * rim * (powf(std::max(li, 0.f), 1.6f) * .85f + powf(std::max(-li, 0.f), 2.2f) * .55f + .1f); hi += smooth(-9, 0, d) * .1f * li * li;
            g = { g.r + hi, g.g + hi, g.b + hi };
            g = { sat(g.r), sat(g.g), sat(g.b) };
            float black = 1 - smooth(-1, 15, a); if (nh.v > .5f) g = mix(g, { 0, 0, 0 }, black);
            float u = px - cx - shake, v = py - cy;   // chữ không phóng theo ô để luôn nét
            over_(g, fb, u + ofw / 2, v + ofh / 2, ab); over_(g, fa, u + fw / 2, v + fh / 2, aa);
            if (ring && hasFace && faceIn > 0) ringAt(g, u + fw / 2 - (fw - 34), v, aa);
            float cov = sat(.5f - d * scale); o[X] = pack(g, std::max(cov, sa * (1 - cov)));
        }
    }
    void ringAt(V3& g, float u, float v, float alpha) const {
        float r = hypotf(u, v), d = fabsf(r - 20.5f) - 1; if (d > 1) return;
        float ang = atan2f(u, -v) / 6.2831853f; if (ang < 0) ang += 1;
        if (ang < left / span) g = mix(g, light ? V3{ .1f, .1f, .12f } : LIME, sat(.5f - d * scale) * alpha);
    }
};
