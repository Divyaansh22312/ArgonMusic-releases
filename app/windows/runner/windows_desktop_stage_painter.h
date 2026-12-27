#ifndef RUNNER_WINDOWS_DESKTOP_STAGE_PAINTER_H_
#define RUNNER_WINDOWS_DESKTOP_STAGE_PAINTER_H_

#include <windows.h>
#include <gdiplus.h>

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <memory>
#include <string>
#include <vector>

namespace argon_stage {

struct StageWordNode {
  std::wstring text;
  std::wstring symbol;
  float x_norm = 0.5f;
  float y_norm = 0.55f;
  bool emphasized = false;
  int line_index = 0;
};

struct StageEdge {
  int from_index = 0;
  int to_index = 0;
  bool secondary = false;
};

struct StagePalette {
  Gdiplus::Color deep_base;
  Gdiplus::Color mid_silk;
  Gdiplus::Color ink;
  Gdiplus::Color accent;
  Gdiplus::Color secondary_glow;
  Gdiplus::Color border_glow;
  bool is_light = false;
  bool transparent = false;
  bool uses_cover_art = false;
};

inline StagePalette ResolveStagePalette(const std::string& backdrop,
                                        uint32_t theme_accent_argb) {
  uint8_t ar = static_cast<uint8_t>((theme_accent_argb >> 16) & 0xFF);
  uint8_t ag = static_cast<uint8_t>((theme_accent_argb >> 8) & 0xFF);
  uint8_t ab = static_cast<uint8_t>(theme_accent_argb & 0xFF);
  if ((ar * 299 + ag * 587 + ab * 114) / 1000 < 90) {
    ar = static_cast<uint8_t>(std::min(255, ar + 100));
    ag = static_cast<uint8_t>(std::min(255, ag + 70));
    ab = static_cast<uint8_t>(std::min(255, ab + 90));
  }
  Gdiplus::Color dyn(255, ar, ag, ab);

  StagePalette p{};
  p.ink = Gdiplus::Color(255, 255, 255, 255);
  p.secondary_glow = Gdiplus::Color(255, 74, 222, 128);
  p.border_glow = Gdiplus::Color(255, 255, 255, 255);

  if (backdrop == "transparent") {
    p.deep_base = Gdiplus::Color(0, 0, 0, 0);
    p.mid_silk = Gdiplus::Color(0, 0, 0, 0);
    p.accent = dyn;
    p.border_glow = dyn;
    p.transparent = true;
    return p;
  }
  if (backdrop == "cover_art") {
    p.deep_base = Gdiplus::Color(255, 6, 6, 10);
    p.mid_silk = Gdiplus::Color(255, 26, 14, 24);
    p.accent = Gdiplus::Color(255, 255, 86, 122);
    p.border_glow = Gdiplus::Color(255, 255, 114, 72);
    p.uses_cover_art = true;
    return p;
  }
  if (backdrop == "black") {
    p.deep_base = Gdiplus::Color(255, 0, 0, 0);
    p.mid_silk = Gdiplus::Color(255, 8, 8, 12);
    p.accent = Gdiplus::Color(255, 255, 94, 108);
    p.border_glow = Gdiplus::Color(255, 255, 106, 61);
    return p;
  }
  if (backdrop == "white") {
    p.deep_base = Gdiplus::Color(255, 247, 247, 245);
    p.mid_silk = Gdiplus::Color(255, 232, 230, 224);
    p.ink = Gdiplus::Color(255, 20, 20, 24);
    p.accent = Gdiplus::Color(255, 225, 29, 72);
    p.secondary_glow = Gdiplus::Color(255, 37, 99, 235);
    p.border_glow = Gdiplus::Color(255, 24, 24, 30);
    p.is_light = true;
    return p;
  }
  if (backdrop == "blue") {
    p.deep_base = Gdiplus::Color(255, 3, 10, 28);
    p.mid_silk = Gdiplus::Color(255, 18, 56, 140);
    p.accent = Gdiplus::Color(255, 56, 189, 248);
    p.border_glow = Gdiplus::Color(255, 96, 165, 250);
    return p;
  }
  if (backdrop == "obsidian") {
    p.deep_base = Gdiplus::Color(255, 5, 7, 14);
    p.mid_silk = Gdiplus::Color(255, 20, 33, 61);
    p.accent = Gdiplus::Color(255, 96, 165, 250);
    return p;
  }
  if (backdrop == "gold") {
    p.deep_base = Gdiplus::Color(255, 20, 7, 8);
    p.mid_silk = Gdiplus::Color(255, 74, 24, 31);
    p.accent = Gdiplus::Color(255, 230, 193, 110);
    p.border_glow = Gdiplus::Color(255, 255, 245, 220);
    return p;
  }
  if (backdrop == "emerald") {
    p.deep_base = Gdiplus::Color(255, 4, 20, 14);
    p.mid_silk = Gdiplus::Color(255, 12, 59, 43);
    p.accent = Gdiplus::Color(255, 52, 211, 153);
    p.border_glow = Gdiplus::Color(255, 52, 211, 153);
    return p;
  }
  if (backdrop == "violet") {
    p.deep_base = Gdiplus::Color(255, 14, 4, 26);
    p.mid_silk = Gdiplus::Color(255, 59, 18, 102);
    p.accent = Gdiplus::Color(255, 255, 64, 154);
    p.border_glow = Gdiplus::Color(255, 232, 121, 249);
    return p;
  }
  // Default: crimson velvet
  p.deep_base = Gdiplus::Color(255, 26, 2, 5);
  p.mid_silk = Gdiplus::Color(255, 107, 8, 18);
  p.accent = Gdiplus::Color(255, 255, 94, 108);
  return p;
}

inline std::unique_ptr<Gdiplus::FontFamily> CreateSafeFontFamily(
    const std::wstring& requested) {
  if (!requested.empty()) {
    auto ff = std::make_unique<Gdiplus::FontFamily>(requested.c_str());
    if (ff && ff->GetLastStatus() == Gdiplus::Ok) {
      return ff;
    }
  }
  return std::make_unique<Gdiplus::FontFamily>(L"Segoe UI");
}

inline std::wstring ToUpperWide(const std::wstring& s) {
  std::wstring out = s;
  for (wchar_t& ch : out) {
    ch = static_cast<wchar_t>(towupper(ch));
  }
  return out;
}

inline std::wstring ToLowerWide(const std::wstring& s) {
  std::wstring out = s;
  for (wchar_t& ch : out) {
    ch = static_cast<wchar_t>(towlower(ch));
  }
  return out;
}

inline float EaseOutCubic(float t) {
  float inv = 1.0f - std::clamp(t, 0.0f, 1.0f);
  return 1.0f - inv * inv * inv;
}

inline void DrawStageClockHeader(Gdiplus::Graphics& g, float w,
                                 const StagePalette& pal) {
  SYSTEMTIME st{};
  GetLocalTime(&st);
  static const wchar_t* kDays[] = {L"Sun", L"Mon", L"Tue", L"Wed",
                                   L"Thu", L"Fri", L"Sat"};
  static const wchar_t* kMonths[] = {L"Jan", L"Feb", L"Mar", L"Apr",
                                     L"May", L"Jun", L"Jul", L"Aug",
                                     L"Sep", L"Oct", L"Nov", L"Dec"};
  wchar_t date_buf[64]{};
  swprintf_s(date_buf, L"%s %d %s", kDays[st.wDayOfWeek % 7], st.wDay,
             kMonths[(st.wMonth - 1) % 12]);
  wchar_t time_buf[32]{};
  swprintf_s(time_buf, L"%02d:%02d", st.wHour, st.wMinute);

  auto serif = CreateSafeFontFamily(L"Georgia");
  Gdiplus::Font date_font(serif.get(), 17.0f, Gdiplus::FontStyleRegular,
                          Gdiplus::UnitPixel);
  Gdiplus::Font time_font(serif.get(), 72.0f, Gdiplus::FontStyleBold,
                          Gdiplus::UnitPixel);

  Gdiplus::StringFormat center_fmt;
  center_fmt.SetAlignment(Gdiplus::StringAlignmentCenter);
  center_fmt.SetLineAlignment(Gdiplus::StringAlignmentNear);

  Gdiplus::Color shadow_col = pal.is_light ? Gdiplus::Color(40, 255, 255, 255)
                                           : Gdiplus::Color(150, 0, 0, 0);
  Gdiplus::SolidBrush shadow_b(shadow_col);
  Gdiplus::SolidBrush date_b(
      Gdiplus::Color(225, pal.ink.GetR(), pal.ink.GetG(), pal.ink.GetB()));
  Gdiplus::SolidBrush time_b(
      Gdiplus::Color(244, pal.ink.GetR(), pal.ink.GetG(), pal.ink.GetB()));

  g.DrawString(date_buf, -1, &date_font, Gdiplus::RectF(0, 34.0f, w, 28.0f),
               &center_fmt, &shadow_b);
  g.DrawString(date_buf, -1, &date_font, Gdiplus::RectF(0, 32.0f, w, 28.0f),
               &center_fmt, &date_b);

  g.DrawString(time_buf, -1, &time_font, Gdiplus::RectF(0, 56.0f, w, 92.0f),
               &center_fmt, &shadow_b);
  g.DrawString(time_buf, -1, &time_font, Gdiplus::RectF(0, 52.0f, w, 92.0f),
               &center_fmt, &time_b);
}

inline void DrawStagePerimeterGlow(Gdiplus::Graphics& g, float w, float h,
                                   const StagePalette& pal, float energy) {
  float e = std::clamp(energy, 0.35f, 1.0f);
  Gdiplus::Color c = pal.border_glow;
  Gdiplus::Pen outer(Gdiplus::Color(static_cast<BYTE>(48 * e), c.GetR(), c.GetG(), c.GetB()),
                     14.0f);
  Gdiplus::Pen mid(Gdiplus::Color(static_cast<BYTE>(115 * e), c.GetR(), c.GetG(), c.GetB()),
                   5.5f);
  Gdiplus::Pen core(Gdiplus::Color(static_cast<BYTE>(220 * e), c.GetR(), c.GetG(), c.GetB()),
                    2.0f);
  g.DrawRectangle(&outer, 4.0f, 4.0f, w - 8.0f, h - 8.0f);
  g.DrawRectangle(&mid, 4.0f, 4.0f, w - 8.0f, h - 8.0f);
  g.DrawRectangle(&core, 4.0f, 4.0f, w - 8.0f, h - 8.0f);
}

inline void DrawStageCrosshair(Gdiplus::Graphics& g, float cx, float cy,
                               Gdiplus::Color ink, float alpha_scale) {
  const float r = 15.0f;
  const float arm = 6.5f;
  BYTE a_halo = static_cast<BYTE>(std::clamp(88.0f * alpha_scale, 0.0f, 255.0f));
  BYTE a_line = static_cast<BYTE>(std::clamp(242.0f * alpha_scale, 0.0f, 255.0f));

  Gdiplus::Pen halo(Gdiplus::Color(a_halo, ink.GetR(), ink.GetG(), ink.GetB()),
                    4.2f);
  Gdiplus::Pen pen(Gdiplus::Color(a_line, ink.GetR(), ink.GetG(), ink.GetB()),
                   1.5f);
  Gdiplus::SolidBrush dot(
      Gdiplus::Color(a_line, ink.GetR(), ink.GetG(), ink.GetB()));

  g.DrawEllipse(&halo, cx - r - 2.0f, cy - r - 2.0f, (r + 2.0f) * 2.0f,
                (r + 2.0f) * 2.0f);
  g.DrawEllipse(&pen, cx - r, cy - r, r * 2.0f, r * 2.0f);
  g.DrawLine(&pen, cx - r - arm, cy, cx + r + arm, cy);
  g.DrawLine(&pen, cx, cy - r - arm, cx, cy + r + arm);
  g.FillEllipse(&dot, cx - 2.6f, cy - 2.6f, 5.2f, 5.2f);
}

inline void PaintDesktopConstellation(
    Gdiplus::Graphics& g, float w, float h, const StagePalette& pal,
    const std::vector<StageWordNode>& nodes,
    const std::vector<StageEdge>& edges, int active_idx, int prev_idx,
    float reticle_t, float pop_t, bool motion_blur,
    const std::wstring& font_name, float scale = 1.30f) {
  if (nodes.empty() || active_idx < 0) return;
  int safe_active = std::clamp(active_idx, 0, static_cast<int>(nodes.size()) - 1);
  int safe_prev = std::clamp(prev_idx, 0, static_cast<int>(nodes.size()) - 1);
  float eased = EaseOutCubic(reticle_t);
  float pop_ease = EaseOutCubic(pop_t);

  // 1. Edges
  for (const auto& e : edges) {
    if (e.from_index > safe_active || e.to_index > safe_active) continue;
    if (e.from_index < 0 || e.to_index < 0 ||
        e.from_index >= static_cast<int>(nodes.size()) ||
        e.to_index >= static_cast<int>(nodes.size())) {
      continue;
    }
    float x1 = nodes[e.from_index].x_norm * w;
    float y1 = nodes[e.from_index].y_norm * h;
    float x2 = nodes[e.to_index].x_norm * w;
    float y2 = nodes[e.to_index].y_norm * h;
    if (e.to_index == safe_active) {
      x2 = x1 + (x2 - x1) * eased;
      y2 = y1 + (y2 - y1) * eased;
    }
    Gdiplus::Pen p(
        Gdiplus::Color(e.secondary ? 86 : 184, pal.ink.GetR(), pal.ink.GetG(),
                       pal.ink.GetB()),
        e.secondary ? 0.9f : 1.35f);
    g.DrawLine(&p, x1, y1, x2, y2);
  }

  auto ff = CreateSafeFontFamily(font_name);
  Gdiplus::StringFormat fmt;
  fmt.SetAlignment(Gdiplus::StringAlignmentCenter);
  fmt.SetLineAlignment(Gdiplus::StringAlignmentNear);
  fmt.SetFormatFlags(Gdiplus::StringFormatFlagsNoClip);

  // 2. Nodes + words
  for (int i = 0; i <= safe_active; ++i) {
    const auto& n = nodes[i];
    float px = n.x_norm * w;
    float py = n.y_norm * h;
    bool is_cur = (i == safe_active);

    Gdiplus::SolidBrush dot_b(Gdiplus::Color(is_cur ? 255 : 196, pal.ink.GetR(),
                                             pal.ink.GetG(), pal.ink.GetB()));
    float dr = is_cur ? 3.5f : 2.3f;
    g.FillEllipse(&dot_b, px - dr, py - dr, dr * 2.0f, dr * 2.0f);

    float fs = (n.emphasized ? 44.0f : (is_cur ? 26.0f : 16.0f)) * scale;
    if (is_cur) fs *= (0.88f + 0.12f * pop_ease);
    BYTE alpha = static_cast<BYTE>(is_cur ? (120 + 135 * pop_ease)
                                          : (n.emphasized ? 235 : 200));
    Gdiplus::Font font(ff.get(), fs,
                       (n.emphasized || is_cur) ? Gdiplus::FontStyleBold
                                                : Gdiplus::FontStyleRegular,
                       Gdiplus::UnitPixel);
    float dy = (n.emphasized ? 14.0f : 9.0f) +
               (is_cur ? (1.0f - pop_ease) * 10.0f : 0.0f);
    float box_w = 460.0f * std::max(1.0f, scale);
    float box_h = std::max(72.0f, fs * 1.45f);
    Gdiplus::RectF box(std::clamp(px - box_w * 0.5f, 16.0f, std::max(16.0f, w - box_w - 16.0f)),
                       std::clamp(py + dy, 130.0f, std::max(130.0f, h - box_h - 16.0f)), box_w, box_h);

    if (motion_blur && is_cur && pop_t < 0.85f) {
      float b = 1.0f - pop_t;
      for (int pass = 2; pass >= 1; --pass) {
        Gdiplus::SolidBrush gb(
            Gdiplus::Color(static_cast<BYTE>((alpha * 0.22f * b) / pass),
                           pal.ink.GetR(), pal.ink.GetG(), pal.ink.GetB()));
        Gdiplus::RectF gbox = box;
        gbox.Y += pass * 5.0f * b;
        g.DrawString(n.text.c_str(), -1, &font, gbox, &fmt, &gb);
      }
    }

    Gdiplus::SolidBrush sb(
        Gdiplus::Color(pal.is_light ? 36 : 140, 0, 0, 0));
    Gdiplus::RectF sbox = box;
    sbox.X += 1.5f;
    sbox.Y += 2.0f;
    g.DrawString(n.text.c_str(), -1, &font, sbox, &fmt, &sb);

    Gdiplus::SolidBrush tb(
        Gdiplus::Color(alpha, pal.ink.GetR(), pal.ink.GetG(), pal.ink.GetB()));
    g.DrawString(n.text.c_str(), -1, &font, box, &fmt, &tb);
  }

  // 3. Gliding reticle with directional velocity motion blur
  float x1 = nodes[safe_prev].x_norm * w;
  float y1 = nodes[safe_prev].y_norm * h;
  float x2 = nodes[safe_active].x_norm * w;
  float y2 = nodes[safe_active].y_norm * h;
  float rx = x1 + (x2 - x1) * eased;
  float ry = y1 + (y2 - y1) * eased;

  if (motion_blur && safe_prev != safe_active && reticle_t < 0.96f) {
    float speed = 1.0f - eased;
    for (int s = 4; s >= 1; --s) {
      float lag = std::clamp(eased - s * 0.055f * speed, 0.0f, 1.0f);
      float gx = x1 + (x2 - x1) * lag;
      float gy = y1 + (y2 - y1) * lag;
      DrawStageCrosshair(g, gx, gy, pal.ink, (0.30f * speed) / s);
    }
  }
  DrawStageCrosshair(g, rx, ry, pal.ink, 1.0f);
}

inline void PaintDesktopKineticStack(Gdiplus::Graphics& g, float w, float h,
                                     const StagePalette& pal,
                                     const std::vector<StageWordNode>& nodes,
                                     int active_idx, float pop_t,
                                     bool motion_blur,
                                     const std::wstring& font_name,
                                     float scale = 1.30f) {
  if (nodes.empty() || active_idx < 0) return;
  int safe_active = std::clamp(active_idx, 0, static_cast<int>(nodes.size()) - 1);
  int start_idx = std::max(0, safe_active - 2);
  int count = safe_active - start_idx + 1;
  float pop_ease = EaseOutCubic(pop_t);

  auto ff = CreateSafeFontFamily(font_name);
  Gdiplus::StringFormat fmt;
  fmt.SetAlignment(Gdiplus::StringAlignmentCenter);
  fmt.SetLineAlignment(Gdiplus::StringAlignmentCenter);
  fmt.SetFormatFlags(Gdiplus::StringFormatFlagsNoClip);

  float base_fs = std::clamp(std::min(w, h) * 0.105f * scale, 44.0f, 136.0f);
  float line_h = base_fs * 1.12f;
  float start_y = (h * 0.57f) - (count * line_h) * 0.5f;

  for (int i = start_idx; i <= safe_active; ++i) {
    const auto& n = nodes[i];
    bool is_active = (i == safe_active);
    int rel = i - start_idx;
    bool use_accent = (i % 2 == 1) || n.emphasized;
    Gdiplus::Color col = use_accent ? pal.accent : pal.ink;

    float mult = is_active ? (n.emphasized ? 1.15f : 1.02f)
                           : (rel == 0 && count == 3 ? 0.72f : 0.88f);
    if (n.text.size() >= 9) mult *= 0.82f;
    float fs = base_fs * mult * (is_active ? (0.84f + 0.16f * pop_ease) : 1.0f);
    BYTE alpha = static_cast<BYTE>(is_active ? (95 + 160 * pop_ease)
                                             : (rel == 0 && count == 3 ? 165 : 222));
    float y = start_y + rel * line_h +
              (is_active ? (1.0f - pop_ease) * 32.0f : (1.0f - pop_ease) * 12.0f);

    std::wstring display = n.text;
    if (!n.symbol.empty()) {
      display = (i % 2 == 0) ? (n.symbol + L" " + n.text)
                             : (n.text + L" " + n.symbol);
    }

    Gdiplus::Font font(ff.get(), fs, Gdiplus::FontStyleBold, Gdiplus::UnitPixel);
    Gdiplus::RectF box(w * 0.08f, y, w * 0.84f, line_h * 1.1f);

    if (motion_blur && pop_t < 0.88f) {
      float b = (1.0f - pop_t) * (is_active ? 1.0f : 0.35f);
      for (int pass = 3; pass >= 1; --pass) {
        Gdiplus::SolidBrush gb(
            Gdiplus::Color(static_cast<BYTE>((alpha * 0.18f * b) / pass),
                           col.GetR(), col.GetG(), col.GetB()));
        Gdiplus::RectF gbox = box;
        gbox.Y += pass * 8.5f * b;
        g.DrawString(display.c_str(), -1, &font, gbox, &fmt, &gb);
      }
    }

    Gdiplus::SolidBrush sb(Gdiplus::Color(pal.is_light ? 40 : 155, 0, 0, 0));
    Gdiplus::RectF sbox = box;
    sbox.Y += 4.0f;
    g.DrawString(display.c_str(), -1, &font, sbox, &fmt, &sb);

    Gdiplus::SolidBrush tb(
        Gdiplus::Color(alpha, col.GetR(), col.GetG(), col.GetB()));
    g.DrawString(display.c_str(), -1, &font, box, &fmt, &tb);
  }
}

inline void PaintDesktopKineticStage(Gdiplus::Graphics& g, float w, float h,
                                     const StagePalette& pal, int phrase_index,
                                     const std::vector<StageWordNode>& nodes,
                                     int active_idx, int prev_idx,
                                     float reticle_t, float pop_t,
                                     bool motion_blur, float beat,
                                     const std::wstring& font_name,
                                     float scale = 1.30f) {
  if (nodes.empty() || active_idx < 0) return;
  int safe_active = std::clamp(active_idx, 0, static_cast<int>(nodes.size()) - 1);
  int safe_prev = std::clamp(prev_idx, 0, static_cast<int>(nodes.size()) - 1);
  float eased = EaseOutCubic(reticle_t);
  float pop_ease = EaseOutCubic(pop_t);

  auto ff = CreateSafeFontFamily(font_name);
  int mode = std::abs(phrase_index) % 3;

  if (mode == 2) {
    // Glowing Horizontal Metro Timeline (Video 1)
    int active_line = nodes[safe_active].line_index;
    std::vector<int> line_idxs;
    for (int i = 0; i < static_cast<int>(nodes.size()); ++i) {
      if (nodes[i].line_index == active_line) line_idxs.push_back(i);
    }
    if (line_idxs.empty()) {
      for (int i = 0; i < static_cast<int>(nodes.size()); ++i) line_idxs.push_back(i);
    }
    int count = static_cast<int>(line_idxs.size());
    float rail_y = h * 0.56f;
    float left_x = w * 0.10f;
    float right_x = w * 0.90f;
    float span = std::max(120.0f, right_x - left_x);
    auto node_x = [&](int s) -> float {
      if (count <= 1) return w * 0.5f;
      return left_x + (static_cast<float>(s) / (count - 1)) * span;
    };

    int active_slot = 0;
    int prev_slot = 0;
    for (int s = 0; s < count; ++s) {
      if (line_idxs[s] == safe_active) active_slot = s;
      if (line_idxs[s] == safe_prev) prev_slot = s;
    }
    float cursor_x =
        node_x(prev_slot) + (node_x(active_slot) - node_x(prev_slot)) * eased;

    Gdiplus::Pen dim_rail(
        Gdiplus::Color(58, pal.ink.GetR(), pal.ink.GetG(), pal.ink.GetB()),
        3.0f);
    g.DrawLine(&dim_rail, 0.0f, rail_y + 24.0f, left_x, rail_y);
    g.DrawLine(&dim_rail, left_x, rail_y, right_x, rail_y);
    g.DrawLine(&dim_rail, right_x, rail_y, w, rail_y - 24.0f);

    Gdiplus::Color neon = pal.secondary_glow;
    Gdiplus::Pen glow_rail(
        Gdiplus::Color(72, neon.GetR(), neon.GetG(), neon.GetB()), 11.0f);
    glow_rail.SetEndCap(Gdiplus::LineCapRound);
    Gdiplus::Pen core_rail(neon, 3.8f);
    core_rail.SetEndCap(Gdiplus::LineCapRound);
    g.DrawLine(&glow_rail, left_x, rail_y, cursor_x, rail_y);
    g.DrawLine(&core_rail, left_x, rail_y, cursor_x, rail_y);

    if (motion_blur && prev_slot != active_slot && reticle_t < 0.95f) {
      float sp = 1.0f - eased;
      for (int pass = 3; pass >= 1; --pass) {
        float lag = std::clamp(eased - pass * 0.08f * sp, 0.0f, 1.0f);
        float gx = node_x(prev_slot) + (node_x(active_slot) - node_x(prev_slot)) * lag;
        Gdiplus::SolidBrush gb(
            Gdiplus::Color(static_cast<BYTE>((78.0f * sp) / pass), neon.GetR(),
                           neon.GetG(), neon.GetB()));
        float gr = 8.0f + pass * 2.0f;
        g.FillEllipse(&gb, gx - gr, rail_y - gr, gr * 2.0f, gr * 2.0f);
      }
    }

    Gdiplus::StringFormat fmt;
    fmt.SetAlignment(Gdiplus::StringAlignmentCenter);
    fmt.SetLineAlignment(Gdiplus::StringAlignmentNear);
    fmt.SetFormatFlags(Gdiplus::StringFormatFlagsNoClip);
    float fs = std::clamp((w / std::max(18.0f, count * 4.6f)) * scale, 18.0f, 42.0f);
    float cell_w = std::max(110.0f, span / std::max(1, count - 1) + 36.0f);
    float cell_h = std::max(120.0f, fs * 2.8f);

    for (int s = 0; s < count; ++s) {
      const auto& n = nodes[line_idxs[s]];
      float nx = node_x(s);
      bool passed = s <= active_slot;
      bool cur = s == active_slot;
      float nr = cur ? (8.5f + beat * 3.0f) : 5.5f;
      Gdiplus::SolidBrush nb(passed ? neon
                                    : Gdiplus::Color(76, pal.ink.GetR(),
                                                     pal.ink.GetG(), pal.ink.GetB()));
      g.FillEllipse(&nb, nx - nr, rail_y - nr, nr * 2.0f, nr * 2.0f);
      Gdiplus::SolidBrush inner(cur ? Gdiplus::Color(255, 255, 255, 255)
                                    : Gdiplus::Color(255, 10, 10, 14));
      g.FillEllipse(&inner, nx - nr * 0.45f, rail_y - nr * 0.45f, nr * 0.9f,
                    nr * 0.9f);

      Gdiplus::Font font(ff.get(), cur ? fs * 1.22f : fs,
                         cur ? Gdiplus::FontStyleBold : Gdiplus::FontStyleRegular,
                         Gdiplus::UnitPixel);
      BYTE ta = cur ? 255 : (passed ? 205 : 85);
      Gdiplus::SolidBrush tb(
          Gdiplus::Color(ta, pal.ink.GetR(), pal.ink.GetG(), pal.ink.GetB()));
      g.DrawString(n.text.c_str(), -1, &font,
                   Gdiplus::RectF(nx - cell_w * 0.5f, rail_y + 22.0f, cell_w, cell_h),
                   &fmt, &tb);
    }

    Gdiplus::SolidBrush head(Gdiplus::Color(255, 255, 255, 255));
    g.FillEllipse(&head, cursor_x - 4.5f, rail_y - 4.5f, 9.0f, 9.0f);
    return;
  }

  if (mode == 1) {
    // Poster Block-Highlight Collage (Video 1 "CUT THAT IVORY")
    int start_idx = std::max(0, safe_active - 7);
    int total = safe_active - start_idx + 1;
    float fs = std::clamp(std::min(w, h) * 0.082f * scale, 34.0f, 98.0f);
    float row_h = fs * 1.15f;
    int rows = (total + 2) / 3;
    float start_y = h * 0.56f - (rows * row_h) * 0.5f;

    Gdiplus::Font bold_font(ff.get(), fs, Gdiplus::FontStyleBold,
                            Gdiplus::UnitPixel);
    Gdiplus::StringFormat fmt;
    fmt.SetAlignment(Gdiplus::StringAlignmentCenter);
    fmt.SetLineAlignment(Gdiplus::StringAlignmentCenter);
    fmt.SetFormatFlags(Gdiplus::StringFormatFlagsNoClip);

    Gdiplus::Color hl_ink =
        ((pal.accent.GetR() * 299 + pal.accent.GetG() * 587 +
          pal.accent.GetB() * 114) /
             1000 >
         150)
            ? Gdiplus::Color(255, 16, 16, 20)
            : Gdiplus::Color(255, 255, 255, 255);

    for (int r = 0; r < rows; ++r) {
      int r_start = start_idx + r * 3;
      int r_end = std::min(safe_active + 1, r_start + 3);
      std::vector<float> widths;
      float total_w = 0.0f;
      for (int i = r_start; i < r_end; ++i) {
        std::wstring up = ToUpperWide(nodes[i].text);
        Gdiplus::RectF m;
        g.MeasureString(up.c_str(), -1, &bold_font, Gdiplus::PointF(0, 0), &m);
        widths.push_back(m.Width + 14.0f);
        total_w += m.Width + 28.0f;
      }

      float cx = (w - total_w) * 0.5f;
      float ry = start_y + r * row_h;
      for (int k = 0; k < r_end - r_start; ++k) {
        int gi = r_start + k;
        bool is_act = (gi == safe_active);
        bool hl = is_act || (nodes[gi].emphasized && r % 2 == 0);
        float ww = widths[k];
        float shift_x = is_act ? (1.0f - pop_ease) * 24.0f : 0.0f;
        Gdiplus::RectF box(cx + shift_x, ry, ww + 12.0f, row_h * 0.90f);

        if (hl) {
          if (motion_blur && is_act && pop_t < 0.85f) {
            float b = 1.0f - pop_t;
            Gdiplus::SolidBrush hb(Gdiplus::Color(
                static_cast<BYTE>(85 * b), pal.accent.GetR(), pal.accent.GetG(),
                pal.accent.GetB()));
            g.FillRectangle(&hb, box.X + 16.0f * b, box.Y, box.Width, box.Height);
          }
          Gdiplus::SolidBrush fill(pal.accent);
          g.FillRectangle(&fill, box);
        }

        std::wstring up = ToUpperWide(nodes[gi].text);
        Gdiplus::SolidBrush tb(hl ? hl_ink : pal.ink);
        g.DrawString(up.c_str(), -1, &bold_font, box, &fmt, &tb);
        cx += ww + 24.0f;
      }
    }
    return;
  }

  // Mode 0: 3D Depth Float
  int active_line = nodes[safe_active].line_index;
  std::wstring full_line;
  for (const auto& n : nodes) {
    if (n.line_index == active_line) {
      if (!full_line.empty()) full_line += L" ";
      full_line += n.text;
    }
  }
  float fs = std::clamp(w * 0.044f, 28.0f, 56.0f);
  Gdiplus::Font font(ff.get(), fs, Gdiplus::FontStyleBold, Gdiplus::UnitPixel);
  Gdiplus::StringFormat fmt;
  fmt.SetAlignment(Gdiplus::StringAlignmentCenter);
  fmt.SetLineAlignment(Gdiplus::StringAlignmentCenter);
  fmt.SetFormatFlags(Gdiplus::StringFormatFlagsNoClip);
  float shift = (1.0f - pop_ease) * 22.0f;
  Gdiplus::RectF box(w * 0.08f + shift, h * 0.48f, w * 0.84f, h * 0.18f);

  if (motion_blur && pop_t < 0.84f) {
    float b = 1.0f - pop_t;
    for (int pass = 2; pass >= 1; --pass) {
      Gdiplus::SolidBrush gb(
          Gdiplus::Color(static_cast<BYTE>((60.0f * b) / pass), pal.ink.GetR(),
                         pal.ink.GetG(), pal.ink.GetB()));
      Gdiplus::RectF gbox = box;
      gbox.X += pass * 11.0f * b;
      g.DrawString(full_line.c_str(), -1, &font, gbox, &fmt, &gb);
    }
  }
  Gdiplus::SolidBrush sb(Gdiplus::Color(pal.is_light ? 40 : 150, 0, 0, 0));
  Gdiplus::RectF sbox = box;
  sbox.Y += 4.0f;
  g.DrawString(full_line.c_str(), -1, &font, sbox, &fmt, &sb);
  Gdiplus::SolidBrush tb(pal.ink);
  g.DrawString(full_line.c_str(), -1, &font, box, &fmt, &tb);
}

inline void PaintDesktopEchoWave(Gdiplus::Graphics& g, float w, float h,
                                 const StagePalette& pal,
                                 const std::vector<StageWordNode>& nodes,
                                 int active_idx, float pop_t, bool motion_blur,
                                 float beat, float phase,
                                 const std::wstring& font_name,
                                 float scale = 1.30f) {
  if (nodes.empty() || active_idx < 0) return;
  int safe_active = std::clamp(active_idx, 0, static_cast<int>(nodes.size()) - 1);
  float pop_ease = EaseOutCubic(pop_t);

  // 1. Animated luminous soundwave horizon
  float wave_y = h * 0.74f;
  float amp = (14.0f + beat * 36.0f) * std::clamp(scale, 0.8f, 1.5f);
  constexpr int kSteps = 48;
  Gdiplus::PointF pts[kSteps + 1];
  for (int i = 0; i <= kSteps; ++i) {
    float u = static_cast<float>(i) / kSteps;
    float x = w * (0.08f + u * 0.84f);
    float env = std::sin(u * 3.14159265f);
    float y = wave_y + std::sin(u * 18.85f + phase * 3.2f) * amp * env +
              std::cos(u * 34.5f - phase * 2.1f) * (amp * 0.35f) * env;
    pts[i] = Gdiplus::PointF(x, y);
  }
  Gdiplus::Pen glow_w(
      Gdiplus::Color(72, pal.accent.GetR(), pal.accent.GetG(), pal.accent.GetB()),
      9.0f);
  Gdiplus::Pen core_w(pal.secondary_glow, 2.8f);
  g.DrawCurve(&glow_w, pts, kSteps + 1);
  g.DrawCurve(&core_w, pts, kSteps + 1);

  auto ff = CreateSafeFontFamily(font_name);
  Gdiplus::StringFormat fmt;
  fmt.SetAlignment(Gdiplus::StringAlignmentCenter);
  fmt.SetLineAlignment(Gdiplus::StringAlignmentCenter);
  fmt.SetFormatFlags(Gdiplus::StringFormatFlagsNoClip);

  float main_fs = std::clamp(std::min(w, h) * 0.11f * scale, 44.0f, 140.0f);
  float active_fs = main_fs * (0.86f + 0.14f * pop_ease + beat * 0.03f);
  std::wstring up = ToUpperWide(nodes[safe_active].text);
  Gdiplus::RectF box(w * 0.06f, h * 0.42f + (1.0f - pop_ease) * 16.0f,
                     w * 0.88f, h * 0.22f);

  // Chromatic neon echo layers behind active word
  for (int layer = 3; layer >= 1; --layer) {
    float spread = layer * (8.0f + (1.0f - pop_ease) * 16.0f + beat * 8.0f);
    Gdiplus::Color ec = (layer % 2 == 0) ? pal.accent : pal.secondary_glow;
    BYTE ea = static_cast<BYTE>(std::clamp((motion_blur ? 82.0f : 38.0f) / layer, 10.0f, 95.0f));
    Gdiplus::Font ef(ff.get(), active_fs * (1.0f + layer * 0.04f),
                     Gdiplus::FontStyleBold, Gdiplus::UnitPixel);
    Gdiplus::SolidBrush eb(Gdiplus::Color(ea, ec.GetR(), ec.GetG(), ec.GetB()));
    Gdiplus::RectF ebox = box;
    ebox.Y += spread * 0.45f;
    g.DrawString(up.c_str(), -1, &ef, ebox, &fmt, &eb);
  }

  Gdiplus::Font mf(ff.get(), active_fs, Gdiplus::FontStyleBold, Gdiplus::UnitPixel);
  Gdiplus::SolidBrush mb(pal.ink);
  g.DrawString(up.c_str(), -1, &mf, box, &fmt, &mb);
}

inline void PaintDesktopChromaticDrift(Gdiplus::Graphics& g, float w, float h,
                                       const StagePalette& pal,
                                       const std::vector<StageWordNode>& nodes,
                                       int active_idx, float pop_t,
                                       bool motion_blur, float beat, float phase,
                                       const std::wstring& font_name,
                                       float scale = 1.25f) {
  if (nodes.empty() || active_idx < 0) return;
  int safe_active = std::clamp(active_idx, 0, static_cast<int>(nodes.size()) - 1);
  float pop_ease = EaseOutCubic(pop_t);
  float cx = w * 0.5f;
  float cy = h * 0.53f;
  float short_side = std::min(w, h);

  // 1. Vibrant spectral prism blooms (coral, cyan, violet, amber, emerald)
  const Gdiplus::Color hues[5] = {
      Gdiplus::Color(255, 255, 77, 141),
      Gdiplus::Color(255, 0, 229, 255),
      Gdiplus::Color(255, 168, 85, 247),
      Gdiplus::Color(255, 255, 176, 32),
      Gdiplus::Color(255, 16, 185, 129),
  };

  for (int i = 0; i < 4; ++i) {
    float ang = phase * (0.42f + i * 0.13f) + i * 1.57f;
    float orbit_r = short_side * (0.16f + i * 0.04f);
    float px = cx + std::cos(ang) * orbit_r * 1.38f;
    float py = cy + std::sin(ang * 0.88f) * orbit_r * 0.78f;
    Gdiplus::Color c = hues[(i + safe_active) % 5];
    float rad = std::clamp(short_side * (0.44f + beat * 0.07f), 150.0f, 520.0f);

    Gdiplus::GraphicsPath path;
    path.AddEllipse(px - rad, py - rad, rad * 2.0f, rad * 2.0f);
    Gdiplus::PathGradientBrush pgb(&path);
    pgb.SetCenterColor(Gdiplus::Color(static_cast<BYTE>(76 + beat * 24), c.GetR(), c.GetG(), c.GetB()));
    int surround_count = 1;
    Gdiplus::Color zero(0, c.GetR(), c.GetG(), c.GetB());
    pgb.SetSurroundColors(&zero, &surround_count);
    g.FillEllipse(&pgb, px - rad, py - rad, rad * 2.0f, rad * 2.0f);
  }

  // 2. Diagonal prism refraction beam
  float beam_shift = std::sin(phase * 0.65f) * w * 0.06f;
  Gdiplus::PointF b1(cx - w * 0.42f + beam_shift, cy - h * 0.18f);
  Gdiplus::PointF b2(cx + w * 0.42f + beam_shift, cy + h * 0.16f);
  Gdiplus::Color cA = hues[safe_active % 5];
  Gdiplus::Color cB = hues[(safe_active + 1) % 5];
  Gdiplus::LinearGradientBrush bb(
      b1, b2,
      Gdiplus::Color(48, cA.GetR(), cA.GetG(), cA.GetB()),
      Gdiplus::Color(56, cB.GetR(), cB.GetG(), cB.GetB()));
  Gdiplus::Pen bp(&bb, 16.0f + beat * 8.0f);
  bp.SetStartCap(Gdiplus::LineCapRound);
  bp.SetEndCap(Gdiplus::LineCapRound);
  g.DrawLine(&bp, b1, b2);

  Gdiplus::Pen core_bp(Gdiplus::Color(78, 255, 255, 255), 1.3f);
  g.DrawLine(&core_bp, b1, b2);

  // 3. Spectrum hairline + bead below hero word
  float line_w = std::min(w * 0.46f, 360.0f) * (0.94f + beat * 0.08f);
  float line_y = cy + std::clamp(short_side * 0.13f, 50.0f, 100.0f);
  Gdiplus::PointF p1(cx - line_w * 0.5f, line_y);
  Gdiplus::PointF p2(cx + line_w * 0.5f, line_y);
  Gdiplus::LinearGradientBrush lb(
      p1, p2,
      Gdiplus::Color(210, 0, 229, 255),
      Gdiplus::Color(210, 255, 77, 141));
  Gdiplus::Pen lp(&lb, 2.0f);
  lp.SetStartCap(Gdiplus::LineCapRound);
  lp.SetEndCap(Gdiplus::LineCapRound);
  g.DrawLine(&lp, p1, p2);

  float prog = nodes.size() > 1
      ? static_cast<float>(safe_active) / static_cast<float>(nodes.size() - 1)
      : 0.5f;
  float bead_x = (cx - line_w * 0.36f) + line_w * 0.72f * prog;
  float bead_r = 3.6f + beat * 2.0f;
  Gdiplus::SolidBrush bead_b(Gdiplus::Color(245, 255, 255, 255));
  g.FillEllipse(&bead_b, bead_x - bead_r, line_y - bead_r, bead_r * 2.0f, bead_r * 2.0f);

  // 4. Optical Cyan/Magenta Chromatic-Aberration split hero word
  auto ff = CreateSafeFontFamily(font_name);
  Gdiplus::StringFormat fmt;
  fmt.SetAlignment(Gdiplus::StringAlignmentCenter);
  fmt.SetLineAlignment(Gdiplus::StringAlignmentCenter);
  fmt.SetFormatFlags(Gdiplus::StringFormatFlagsNoClip);

  float main_fs = std::clamp(short_side * 0.102f * scale, 36.0f, 122.0f);
  float active_fs = main_fs * (0.90f + 0.10f * pop_ease + beat * 0.035f);
  float spread = (2.4f + beat * 2.8f) * (1.0f + (1.0f - pop_ease) * 0.7f);
  std::wstring word = nodes[safe_active].text;
  Gdiplus::RectF box(w * 0.06f, cy - active_fs * 0.9f + (1.0f - pop_ease) * 10.0f,
                     w * 0.88f, active_fs * 1.9f);
  Gdiplus::Font mf(ff.get(), active_fs, Gdiplus::FontStyleBold, Gdiplus::UnitPixel);

  Gdiplus::SolidBrush cyan_b(Gdiplus::Color(122, 0, 229, 255));
  Gdiplus::RectF cbox = box;
  cbox.X -= spread;
  cbox.Y -= 0.6f;
  g.DrawString(word.c_str(), -1, &mf, cbox, &fmt, &cyan_b);

  Gdiplus::SolidBrush mag_b(Gdiplus::Color(122, 255, 77, 141));
  Gdiplus::RectF mbox = box;
  mbox.X += spread;
  mbox.Y += 0.6f;
  g.DrawString(word.c_str(), -1, &mf, mbox, &fmt, &mag_b);

  Gdiplus::SolidBrush mb(pal.ink);
  g.DrawString(word.c_str(), -1, &mf, box, &fmt, &mb);
}

inline void PaintDesktopNeonVerse(Gdiplus::Graphics& g, float w, float h,
                                  const StagePalette& pal,
                                  const std::vector<StageWordNode>& nodes,
                                  int active_idx, float pop_t, bool motion_blur,
                                  float beat, float phase,
                                  const std::wstring& font_name,
                                  float scale = 1.25f) {
  if (nodes.empty() || active_idx < 0) return;
  int safe_active = std::clamp(active_idx, 0, static_cast<int>(nodes.size()) - 1);
  float short_side = std::min(w, h);
  float size_scale = std::clamp(short_side / 680.0f, 0.65f, 1.35f);

  // 1. Subtle drifting wireframe shapes (rounded rect, triangle, ring, plus)
  struct BgShape {
    float x, y, sz, spd;
    int kind;
  };
  const BgShape shapes[8] = {
      {0.14f, 0.22f, 24.0f, 0.55f, 0}, {0.34f, 0.16f, 20.0f, 0.42f, 2},
      {0.58f, 0.19f, 26.0f, 0.62f, 1}, {0.84f, 0.26f, 22.0f, 0.38f, 2},
      {0.10f, 0.66f, 26.0f, 0.48f, 0}, {0.30f, 0.78f, 20.0f, 0.58f, 3},
      {0.72f, 0.74f, 28.0f, 0.35f, 2}, {0.90f, 0.58f, 34.0f, 0.52f, 3},
  };
  for (int i = 0; i < 8; ++i) {
    const auto& s = shapes[i];
    float px = s.x * w + std::sin(phase * s.spd + i * 1.3f) * w * 0.03f;
    float py = s.y * h + std::cos(phase * s.spd * 0.85f + i * 0.9f) * h * 0.035f;
    float r = s.sz * size_scale * (1.0f + beat * 0.05f);
    Gdiplus::Color tint = (i % 2 == 0) ? pal.ink : pal.accent;
    Gdiplus::Pen sp(Gdiplus::Color(22, tint.GetR(), tint.GetG(), tint.GetB()), 2.0f);
    if (s.kind == 0) {
      g.DrawRectangle(&sp, px - r * 0.7f, py - r * 0.7f, r * 1.4f, r * 1.4f);
    } else if (s.kind == 1) {
      Gdiplus::PointF tri[3] = {
          {px, py - r},
          {px + r * 0.866f, py + r * 0.5f},
          {px - r * 0.866f, py + r * 0.5f},
      };
      g.DrawPolygon(&sp, tri, 3);
    } else if (s.kind == 2) {
      g.DrawEllipse(&sp, px - r * 0.75f, py - r * 0.75f, r * 1.5f, r * 1.5f);
    } else {
      g.DrawLine(&sp, px - r * 0.75f, py, px + r * 0.75f, py);
      g.DrawLine(&sp, px, py - r * 0.75f, px, py + r * 0.75f);
    }
  }

  // 2. Active full-phrase sequential word ribbon
  auto ff = CreateSafeFontFamily(font_name);
  float base_fs = std::clamp(short_side * 0.058f * scale, 22.0f, 54.0f);
  float raw_pop = std::clamp(pop_t, 0.0f, 1.0f);
  float spring = raw_pop < 0.45f ? (raw_pop / 0.45f) * 0.14f
                                 : (1.0f - (raw_pop - 0.45f) / 0.55f) * 0.14f;

  int start_w = std::max(0, safe_active - 3);
  int end_w = std::min(static_cast<int>(nodes.size()), start_w + 8);
  Gdiplus::Font f_norm(ff.get(), base_fs, Gdiplus::FontStyleBold, Gdiplus::UnitPixel);
  Gdiplus::Font f_act(ff.get(), base_fs * (1.06f + spring * 0.5f + beat * 0.03f),
                      Gdiplus::FontStyleBold, Gdiplus::UnitPixel);

  Gdiplus::StringFormat measure_fmt(Gdiplus::StringFormat::GenericTypographic());
  std::vector<float> widths(end_w - start_w, 0.0f);
  float gap = base_fs * 0.28f;
  float total_w = 0.0f;
  for (int i = start_w; i < end_w; ++i) {
    Gdiplus::RectF r;
    Gdiplus::Font* fp = (i == safe_active) ? &f_act : &f_norm;
    g.MeasureString(nodes[i].text.c_str(), -1, fp, Gdiplus::PointF(0, 0),
                    &measure_fmt, &r);
    widths[i - start_w] = r.Width;
    total_w += r.Width + (i > start_w ? gap : 0.0f);
  }

  float cx = (w - total_w) * 0.5f;
  float cy = h * 0.50f;
  for (int i = start_w; i < end_w; ++i) {
    float ww = widths[i - start_w];
    bool is_act = (i == safe_active);
    bool is_past = (i < safe_active);
    if (is_act) {
      float bloom_r = std::max(ww * 0.55f, base_fs * 0.8f);
      Gdiplus::SolidBrush glow_b(
          Gdiplus::Color(static_cast<BYTE>(motion_blur ? 44 : 28),
                         pal.accent.GetR(), pal.accent.GetG(), pal.accent.GetB()));
      g.FillEllipse(&glow_b, cx + ww * 0.5f - bloom_r, cy - bloom_r * 0.65f,
                    bloom_r * 2.0f, bloom_r * 1.3f);
      Gdiplus::SolidBrush act_b(Gdiplus::Color(255, 255, 224, 150));
      g.DrawString(nodes[i].text.c_str(), -1, &f_act,
                   Gdiplus::PointF(cx, cy - base_fs * 0.65f - spring * 14.0f),
                   &measure_fmt, &act_b);
    } else {
      BYTE a = is_past ? 200 : 48;
      Gdiplus::SolidBrush wb(
          Gdiplus::Color(a, pal.ink.GetR(), pal.ink.GetG(), pal.ink.GetB()));
      g.DrawString(nodes[i].text.c_str(), -1, &f_norm,
                   Gdiplus::PointF(cx, cy - base_fs * 0.58f),
                   &measure_fmt, &wb);
    }
    cx += ww + gap;
  }
}

inline void PaintDesktopTimepiece(Gdiplus::Graphics& g, float w, float h,
                                  const StagePalette& pal,
                                  const std::vector<StageWordNode>& nodes,
                                  int active_idx, float pop_t, bool motion_blur,
                                  float beat, float phase,
                                  const std::wstring& font_name,
                                  float scale = 1.25f) {
  if (nodes.empty() || active_idx < 0) return;
  int safe_active = std::clamp(active_idx, 0, static_cast<int>(nodes.size()) - 1);
  float short_side = std::min(w, h);
  float dial_cx = w * 0.28f;
  float dial_cy = h * 0.54f;
  float dial_r = std::clamp(short_side * 0.32f, 110.0f, 250.0f);

  // Helper to draw a precision toothed gear wheel
  auto draw_gear = [&](float gx, float gy, float outer_r, float inner_r, int teeth,
                       float rot, BYTE alpha, float sw, bool spokes) {
    float step = 6.2831853f / static_cast<float>(teeth);
    float body_r = outer_r * 0.91f;
    std::vector<Gdiplus::PointF> pts;
    pts.reserve(teeth * 4);
    for (int i = 0; i < teeth; ++i) {
      float a0 = rot + i * step;
      float a1 = a0 + step * 0.22f;
      float a2 = a0 + step * 0.48f;
      float a3 = a0 + step * 0.70f;
      pts.emplace_back(gx + std::cos(a0) * body_r, gy + std::sin(a0) * body_r);
      pts.emplace_back(gx + std::cos(a1) * outer_r, gy + std::sin(a1) * outer_r);
      pts.emplace_back(gx + std::cos(a2) * outer_r, gy + std::sin(a2) * outer_r);
      pts.emplace_back(gx + std::cos(a3) * body_r, gy + std::sin(a3) * body_r);
    }
    Gdiplus::Pen gp(Gdiplus::Color(alpha, pal.ink.GetR(), pal.ink.GetG(), pal.ink.GetB()), sw);
    g.DrawPolygon(&gp, pts.data(), static_cast<int>(pts.size()));
    g.DrawEllipse(&gp, gx - inner_r, gy - inner_r, inner_r * 2.0f, inner_r * 2.0f);
    if (spokes) {
      for (int s = 0; s < 6; ++s) {
        float sa = rot + s * 1.0471975f;
        g.DrawLine(&gp, gx + std::cos(sa) * (inner_r * 0.35f),
                   gy + std::sin(sa) * (inner_r * 0.35f),
                   gx + std::cos(sa) * body_r, gy + std::sin(sa) * body_r);
      }
    }
  };

  // Subtle compass rings
  Gdiplus::Pen outer_p(Gdiplus::Color(52, pal.ink.GetR(), pal.ink.GetG(), pal.ink.GetB()), 1.0f);
  g.DrawEllipse(&outer_p, dial_cx - dial_r * 1.05f, dial_cy - dial_r * 1.05f,
                dial_r * 2.10f, dial_r * 2.10f);

  // Main rotating escapement wheel + inner hub + sub-gears
  draw_gear(dial_cx, dial_cy, dial_r * 0.93f, dial_r * 0.78f, 44, phase, 140, 1.3f, false);
  float hub_r = dial_r * 0.22f;
  draw_gear(dial_cx, dial_cy, hub_r, hub_r * 0.72f, 16, -phase * 1.6f, 155, 1.2f, false);

  Gdiplus::Pen spoke_p(Gdiplus::Color(86, pal.ink.GetR(), pal.ink.GetG(), pal.ink.GetB()), 1.0f);
  for (int s = 0; s < 6; ++s) {
    float sa = phase * 0.65f + s * 1.0471975f;
    g.DrawLine(&spoke_p, dial_cx + std::cos(sa) * hub_r, dial_cy + std::sin(sa) * hub_r,
               dial_cx + std::cos(sa) * dial_r * 0.78f,
               dial_cy + std::sin(sa) * dial_r * 0.78f);
  }
  draw_gear(dial_cx + std::cos(phase * 0.35f - 1.1f) * dial_r * 0.54f,
            dial_cy + std::sin(phase * 0.35f - 1.1f) * dial_r * 0.54f,
            dial_r * 0.22f, dial_r * 0.14f, 14, phase * -2.1f, 88, 1.0f, true);
  draw_gear(dial_cx + std::cos(phase * 0.35f + 1.0f) * dial_r * 0.58f,
            dial_cy + std::sin(phase * 0.35f + 1.0f) * dial_r * 0.58f,
            dial_r * 0.24f, dial_r * 0.15f, 14, phase * -1.8f, 88, 1.0f, true);

  // 3 o'clock pointer needle pointing into the active lyric row
  Gdiplus::Pen needle_p(Gdiplus::Color(200, pal.accent.GetR(), pal.accent.GetG(), pal.accent.GetB()), 1.5f);
  g.DrawLine(&needle_p, dial_cx + dial_r * 0.56f, dial_cy,
             dial_cx + dial_r * 1.01f, dial_cy);
  Gdiplus::PointF tip[3] = {
      {dial_cx + dial_r * 1.05f, dial_cy},
      {dial_cx + dial_r * 1.00f, dial_cy - 3.8f},
      {dial_cx + dial_r * 1.00f, dial_cy + 3.8f},
  };
  Gdiplus::SolidBrush tip_b(pal.accent);
  g.FillPolygon(&tip_b, tip, 3);

  // Properly wrapped, non-clipped, non-split active lyric block beside 3 o'clock pointer
  auto ff = CreateSafeFontFamily(font_name);
  float active_fs = std::clamp(short_side * 0.044f * scale, 18.0f, 38.0f);
  float right_x = dial_cx + dial_r * 1.12f;
  float avail_w = std::max(160.0f, w - right_x - 48.0f);
  float pop_ease = EaseOutCubic(pop_t);

  Gdiplus::Font f_norm(ff.get(), active_fs, Gdiplus::FontStyleBold, Gdiplus::UnitPixel);
  Gdiplus::Font f_act(ff.get(), active_fs * (1.03f + 0.05f * (1.0f - pop_ease) + beat * 0.025f),
                      Gdiplus::FontStyleBold, Gdiplus::UnitPixel);
  Gdiplus::StringFormat measure_fmt(Gdiplus::StringFormat::GenericTypographic());
  measure_fmt.SetFormatFlags(Gdiplus::StringFormatFlagsMeasureTrailingSpaces);

  struct WordDraw {
    int idx;
    float width;
    float height;
  };
  std::vector<std::vector<WordDraw>> rows(1);
  float cur_w = 0.0f;
  float gap = active_fs * 0.28f;
  for (int i = 0; i < static_cast<int>(nodes.size()); ++i) {
    Gdiplus::Font* fp = (i == safe_active) ? &f_act : &f_norm;
    Gdiplus::RectF r;
    g.MeasureString(nodes[i].text.c_str(), -1, fp, Gdiplus::PointF(0, 0),
                    &measure_fmt, &r);
    float w_item = std::max(r.Width + active_fs * 0.08f, 4.0f);
    float add = rows.back().empty() ? w_item : (w_item + gap);
    if (!rows.back().empty() && cur_w + add > avail_w) {
      rows.emplace_back();
      cur_w = 0.0f;
    }
    rows.back().push_back({i, w_item, std::max(r.Height, active_fs * 1.1f)});
    cur_w += (rows.back().size() == 1 ? w_item : w_item + gap);
  }

  float row_h = active_fs * 1.38f;
  float total_h = static_cast<float>(rows.size()) * row_h;
  float start_y = dial_cy - total_h * 0.5f;

  for (size_t r_idx = 0; r_idx < rows.size(); ++r_idx) {
    float x = right_x;
    float row_y = start_y + static_cast<float>(r_idx) * row_h;
    for (const auto& wd : rows[r_idx]) {
      bool is_act = (wd.idx == safe_active);
      bool is_past = (wd.idx < safe_active);
      Gdiplus::Font* fp = is_act ? &f_act : &f_norm;
      if (is_act) {
        Gdiplus::SolidBrush glow_b(
            Gdiplus::Color(90, pal.accent.GetR(), pal.accent.GetG(), pal.accent.GetB()));
        g.DrawString(nodes[wd.idx].text.c_str(), -1, fp,
                     Gdiplus::PointF(x + 1.5f, row_y + 1.5f - 2.0f * pop_ease),
                     &measure_fmt, &glow_b);
        Gdiplus::SolidBrush ab(pal.accent);
        g.DrawString(nodes[wd.idx].text.c_str(), -1, fp,
                     Gdiplus::PointF(x, row_y - 2.0f * pop_ease),
                     &measure_fmt, &ab);
      } else {
        BYTE a = is_past ? 235 : 96;
        Gdiplus::SolidBrush wb(
            Gdiplus::Color(a, pal.ink.GetR(), pal.ink.GetG(), pal.ink.GetB()));
        g.DrawString(nodes[wd.idx].text.c_str(), -1, fp,
                     Gdiplus::PointF(x, row_y),
                     &measure_fmt, &wb);
      }
      x += wd.width + gap;
    }
  }
}

}  // namespace argon_stage

#endif  // RUNNER_WINDOWS_DESKTOP_STAGE_PAINTER_H_
