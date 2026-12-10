#include "ui.h"

#include <lvgl.h>
#include <stdio.h>

#include "board.h"
#include "sources.h"

namespace {

// Dark, with Apple's dark-mode system colours, as the Mac app's panel uses.
const lv_color_t kBackground = lv_color_hex(0x000000);
const lv_color_t kCard = lv_color_hex(0x1C1C1E);
const lv_color_t kTrack = lv_color_hex(0x2C2C2E);
const lv_color_t kPill = lv_color_hex(0x2C2C2E);
const lv_color_t kText = lv_color_hex(0xFFFFFF);
const lv_color_t kSecondary = lv_color_hex(0x98989F);
const lv_color_t kBlue = lv_color_hex(0x0A84FF);   // the 5-hour bar
const lv_color_t kGreen = lv_color_hex(0x30D158);  // the weekly bar
const lv_color_t kAmber = lv_color_hex(0xFF9F0A);
const lv_color_t kRed = lv_color_hex(0xFF453A);

constexpr int kMargin = 24;
constexpr int kCardWidth = LCD_WIDTH - 2 * kMargin;  // 432
constexpr int kCardHeight = 146;
constexpr int kCardPad = 24;
constexpr int kBarWidth = kCardWidth - 2 * kCardPad;  // 384
constexpr int kBarHeight = 18;

struct Card {
  lv_obj_t* box;
  lv_obj_t* percent;
  lv_obj_t* bar;
  lv_obj_t* paceMark;
  lv_obj_t* resets;
  lv_color_t color;  // the bar's colour when nothing needs attention
};

// One per source, in kSources order: the same layout, its own logo.
struct Screen {
  lv_obj_t* root;
  lv_obj_t* clock;
  Card fiveHour;
  Card weekly;
  lv_obj_t* status;
};

constexpr int kMaxScreens = 8;
Screen screens[kMaxScreens];
int screenCount = 0;
int shown = -1;

// How long a screen takes to slide in when - or + is pressed.
constexpr uint32_t kSlideMs = 220;

lv_obj_t* makeLabel(lv_obj_t* parent, const lv_font_t* font, lv_color_t color) {
  lv_obj_t* l = lv_label_create(parent);
  lv_obj_set_style_text_font(l, font, 0);
  lv_obj_set_style_text_color(l, color, 0);
  lv_label_set_text(l, "");
  return l;
}

// A plain box with no theme styling, scrolling or clicks.
lv_obj_t* makeBox(lv_obj_t* parent) {
  lv_obj_t* o = lv_obj_create(parent);
  lv_obj_remove_style_all(o);
  lv_obj_clear_flag(o, LV_OBJ_FLAG_SCROLLABLE);
  lv_obj_clear_flag(o, LV_OBJ_FLAG_CLICKABLE);
  return o;
}

// A row of children, centred, for the header.
lv_obj_t* makeRow(lv_obj_t* parent, int gap) {
  lv_obj_t* row = makeBox(parent);
  lv_obj_set_size(row, LV_SIZE_CONTENT, LV_SIZE_CONTENT);
  lv_obj_set_flex_flow(row, LV_FLEX_FLOW_ROW);
  lv_obj_set_flex_align(row, LV_FLEX_ALIGN_CENTER, LV_FLEX_ALIGN_CENTER, LV_FLEX_ALIGN_CENTER);
  lv_obj_set_style_pad_column(row, gap, 0);
  return row;
}

Card makeCard(lv_obj_t* screen, int y, const char* label, lv_color_t color) {
  Card c;
  c.color = color;
  c.box = makeBox(screen);
  lv_obj_set_size(c.box, kCardWidth, kCardHeight);
  lv_obj_set_pos(c.box, kMargin, y);
  lv_obj_set_style_bg_color(c.box, kCard, 0);
  lv_obj_set_style_bg_opa(c.box, LV_OPA_COVER, 0);
  lv_obj_set_style_radius(c.box, 28, 0);

  c.percent = makeLabel(c.box, &lv_font_montserrat_48, kText);
  lv_obj_set_pos(c.percent, kCardPad, 14);

  // The window's name in a pill, top right.
  lv_obj_t* pill = makeBox(c.box);
  lv_obj_set_size(pill, LV_SIZE_CONTENT, LV_SIZE_CONTENT);
  lv_obj_set_style_bg_color(pill, kPill, 0);
  lv_obj_set_style_bg_opa(pill, LV_OPA_COVER, 0);
  lv_obj_set_style_radius(pill, LV_RADIUS_CIRCLE, 0);
  lv_obj_set_style_pad_hor(pill, 16, 0);
  lv_obj_set_style_pad_ver(pill, 6, 0);
  lv_obj_align(pill, LV_ALIGN_TOP_RIGHT, -20, 22);
  lv_label_set_text(makeLabel(pill, &lv_font_montserrat_20, kText), label);

  c.bar = lv_bar_create(c.box);
  lv_obj_set_size(c.bar, kBarWidth, kBarHeight);
  lv_obj_set_pos(c.bar, kCardPad, 82);
  lv_bar_set_range(c.bar, 0, 1000);
  lv_obj_set_style_bg_color(c.bar, kTrack, LV_PART_MAIN);
  lv_obj_set_style_bg_opa(c.bar, LV_OPA_COVER, LV_PART_MAIN);
  lv_obj_set_style_radius(c.bar, kBarHeight / 2, LV_PART_MAIN);
  lv_obj_set_style_radius(c.bar, kBarHeight / 2, LV_PART_INDICATOR);
  // A soft glow around the fill, in its own colour.
  lv_obj_set_style_shadow_width(c.bar, 22, LV_PART_INDICATOR);
  lv_obj_set_style_shadow_opa(c.bar, LV_OPA_60, LV_PART_INDICATOR);
  lv_obj_set_style_anim_time(c.bar, 0, 0);
  // The pace marker stands taller than the bar, so let it draw outside.
  lv_obj_add_flag(c.bar, LV_OBJ_FLAG_OVERFLOW_VISIBLE);

  c.paceMark = makeBox(c.bar);
  lv_obj_set_size(c.paceMark, 3, kBarHeight + 10);
  lv_obj_set_style_bg_color(c.paceMark, kText, 0);
  lv_obj_set_style_bg_opa(c.paceMark, LV_OPA_80, 0);
  lv_obj_set_style_radius(c.paceMark, 2, 0);

  c.resets = makeLabel(c.box, &lv_font_montserrat_20, kSecondary);
  lv_obj_set_pos(c.resets, kCardPad, 110);
  return c;
}

lv_color_t barColor(const Card& c, const agy::Bucket& b, agy::Pace p) {
  switch (agy::tint(b, p)) {
    case agy::Tint::Red: return kRed;
    case agy::Tint::Amber: return kAmber;
    default: return c.color;
  }
}

void showCard(Card& c, const agy::Bucket* b) {
  if (!b || !b->present) {
    lv_label_set_text(c.percent, "--");
    lv_bar_set_value(c.bar, 0, LV_ANIM_OFF);
    lv_obj_add_flag(c.paceMark, LV_OBJ_FLAG_HIDDEN);
    lv_label_set_text(c.resets, "");
    return;
  }

  agy::Pace p = agy::pace(*b);
  char pct[8];
  agy::formatPercent(b->remaining, pct, sizeof pct);
  lv_label_set_text(c.percent, pct);

  lv_color_t color = barColor(c, *b, p);
  lv_bar_set_value(c.bar, static_cast<int32_t>(b->remaining * 1000), LV_ANIM_OFF);
  lv_obj_set_style_bg_color(c.bar, color, LV_PART_INDICATOR);
  lv_obj_set_style_shadow_color(c.bar, color, LV_PART_INDICATOR);

  // Where the bar would be if quota went exactly as fast as time.
  float elapsed = agy::elapsedFraction(*b);
  if (elapsed < 0) {
    lv_obj_add_flag(c.paceMark, LV_OBJ_FLAG_HIDDEN);
  } else {
    lv_obj_clear_flag(c.paceMark, LV_OBJ_FLAG_HIDDEN);
    int x = static_cast<int>((1 - elapsed) * kBarWidth) - 1;
    if (x < 0) x = 0;
    if (x > kBarWidth - 3) x = kBarWidth - 3;
    lv_obj_set_pos(c.paceMark, x, -5);
  }

  char when[24], text[48];
  if (b->resetMinutes >= 0) agy::formatDuration(b->resetMinutes, when, sizeof when);
  switch (p) {
    case agy::Pace::NotStarted:
      snprintf(text, sizeof text, "Not started");
      break;
    case agy::Pace::Exhausted:
      snprintf(text, sizeof text, b->resetMinutes >= 0 ? "Used up  ·  resets in %s" : "Used up", when);
      break;
    case agy::Pace::Ahead:
      snprintf(text, sizeof text, b->resetMinutes >= 0 ? "Ahead of pace  ·  resets in %s" : "Ahead of pace", when);
      break;
    case agy::Pace::OnPace:
      snprintf(text, sizeof text, "Resets in %s", when);
      break;
    default:
      text[0] = '\0';
  }
  lv_label_set_text(c.resets, text);
}

Screen makeScreen(const SourceInfo& source) {
  Screen s;
  s.root = lv_obj_create(nullptr);
  lv_obj_set_style_bg_color(s.root, kBackground, 0);
  lv_obj_set_style_bg_opa(s.root, LV_OPA_COVER, 0);
  lv_obj_clear_flag(s.root, LV_OBJ_FLAG_SCROLLABLE);

  lv_obj_t* header = makeRow(s.root, 18);
  lv_obj_align(header, LV_ALIGN_TOP_MID, 0, 22);
  lv_img_set_src(lv_img_create(header), source.logo);
  s.clock = makeLabel(header, &lv_font_montserrat_48, kText);

  s.fiveHour = makeCard(s.root, 96, "5-hour", kBlue);
  s.weekly = makeCard(s.root, 96 + kCardHeight + 14, "Weekly", kGreen);

  s.status = makeLabel(s.root, &lv_font_montserrat_20, kSecondary);
  lv_obj_align(s.status, LV_ALIGN_BOTTOM_MID, 0, -24);
  return s;
}

bool valid(int screen) { return screen >= 0 && screen < screenCount; }

}  // namespace

void ui_begin() {
  screenCount = kSourceCount < kMaxScreens ? kSourceCount : kMaxScreens;
  for (int i = 0; i < screenCount; i++) screens[i] = makeScreen(*kSources[i]);
}

void ui_show(int screen, const agy::Reading& reading, uint32_t nowMs) {
  if (!valid(screen)) return;
  Screen& s = screens[screen];
  if (!reading.ok || reading.groupCount == 0) {
    showCard(s.fiveHour, nullptr);
    showCard(s.weekly, nullptr);
    return;
  }
  // Only the first group: the Mac puts the menu bar's group (Gemini) there.
  uint32_t elapsed = nowMs - reading.receivedAtMs;
  agy::Bucket fiveHour = agy::current(reading.groups[0].fiveHour, elapsed);
  agy::Bucket weekly = agy::current(reading.groups[0].weekly, elapsed);
  showCard(s.fiveHour, &fiveHour);
  showCard(s.weekly, &weekly);
}

void ui_set_clock(const char* text) {
  for (int i = 0; i < screenCount; i++) lv_label_set_text(screens[i].clock, text);
}

void ui_set_status(int screen, const char* text, bool problem) {
  if (!valid(screen)) return;
  lv_label_set_text(screens[screen].status, text ? text : "");
  lv_obj_set_style_text_color(screens[screen].status, problem ? kAmber : kSecondary, 0);
}

void ui_show_screen(int screen, int direction) {
  if (!valid(screen) || screen == shown) return;
  if (shown < 0) {
    // The first time: replace LVGL's empty default screen, and free it.
    lv_obj_t* blank = lv_scr_act();
    lv_scr_load(screens[screen].root);
    if (blank) lv_obj_del(blank);
  } else if (direction == 0) {
    lv_scr_load(screens[screen].root);
  } else {
    // + brings the next screen in from the right, - the previous from the left.
    lv_scr_load_anim(screens[screen].root, direction > 0 ? LV_SCR_LOAD_ANIM_MOVE_LEFT : LV_SCR_LOAD_ANIM_MOVE_RIGHT,
                     kSlideMs, 0, false);
  }
  shown = screen;
}
