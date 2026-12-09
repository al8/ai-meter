#include "ui.h"

#include <lvgl.h>
#include <stdio.h>
#include <string.h>

#include <initializer_list>

#include "board.h"

namespace {

// Apple's dark-mode system colours, as the Mac app's panel uses.
const lv_color_t kBackground = lv_color_hex(0x000000);
const lv_color_t kText = lv_color_hex(0xFFFFFF);
const lv_color_t kSecondary = lv_color_hex(0x8E8E93);
const lv_color_t kTrack = lv_color_hex(0x2C2C2E);
const lv_color_t kGreen = lv_color_hex(0x30D158);
const lv_color_t kAmber = lv_color_hex(0xFF9F0A);
const lv_color_t kRed = lv_color_hex(0xFF453A);

constexpr int kMargin = 32;
constexpr int kContentWidth = LCD_WIDTH - 2 * kMargin;
constexpr int kBarHeight = 14;
constexpr int kOtherRows = 2;

struct BucketRow {
  lv_obj_t* name;
  lv_obj_t* value;
  lv_obj_t* bar;
  lv_obj_t* paceMark;
};

struct OtherRow {
  lv_obj_t* name;
  lv_obj_t* value;
};

lv_obj_t* title;
lv_obj_t* bigPercent;
lv_obj_t* bigCaption;
BucketRow rows[2];
lv_obj_t* divider;
OtherRow others[kOtherRows];
lv_obj_t* status;

lv_obj_t* makeLabel(lv_obj_t* parent, const lv_font_t* font, lv_color_t color) {
  lv_obj_t* l = lv_label_create(parent);
  lv_obj_set_style_text_font(l, font, 0);
  lv_obj_set_style_text_color(l, color, 0);
  lv_label_set_text(l, "");
  return l;
}

lv_color_t colorFor(agy::Tint t) {
  switch (t) {
    case agy::Tint::Red: return kRed;
    case agy::Tint::Amber: return kAmber;
    default: return kGreen;
  }
}

BucketRow makeBucketRow(lv_obj_t* screen, int y) {
  BucketRow r;
  r.name = makeLabel(screen, &lv_font_montserrat_20, kSecondary);
  lv_obj_set_pos(r.name, kMargin, y);
  r.value = makeLabel(screen, &lv_font_montserrat_20, kText);
  lv_obj_align(r.value, LV_ALIGN_TOP_RIGHT, -kMargin, y);

  r.bar = lv_bar_create(screen);
  lv_obj_set_size(r.bar, kContentWidth, kBarHeight);
  lv_obj_set_pos(r.bar, kMargin, y + 34);
  lv_bar_set_range(r.bar, 0, 1000);
  lv_obj_set_style_bg_color(r.bar, kTrack, LV_PART_MAIN);
  lv_obj_set_style_bg_opa(r.bar, LV_OPA_COVER, LV_PART_MAIN);
  lv_obj_set_style_radius(r.bar, kBarHeight / 2, LV_PART_MAIN);
  lv_obj_set_style_radius(r.bar, kBarHeight / 2, LV_PART_INDICATOR);
  lv_obj_set_style_anim_time(r.bar, 0, 0);
  // The pace marker stands taller than the bar, so let it draw outside.
  lv_obj_add_flag(r.bar, LV_OBJ_FLAG_OVERFLOW_VISIBLE);

  r.paceMark = lv_obj_create(r.bar);
  lv_obj_remove_style_all(r.paceMark);
  lv_obj_set_size(r.paceMark, 4, kBarHeight + 12);
  lv_obj_set_style_bg_color(r.paceMark, kText, 0);
  lv_obj_set_style_bg_opa(r.paceMark, LV_OPA_80, 0);
  lv_obj_set_style_radius(r.paceMark, 2, 0);
  return r;
}

void showBucket(BucketRow& r, const char* name, const agy::Bucket& b) {
  if (!b.present) {
    for (lv_obj_t* o : {r.name, r.value, r.bar}) lv_obj_add_flag(o, LV_OBJ_FLAG_HIDDEN);
    return;
  }
  for (lv_obj_t* o : {r.name, r.value, r.bar}) lv_obj_clear_flag(o, LV_OBJ_FLAG_HIDDEN);

  agy::Pace p = agy::pace(b);
  char pct[8], when[24], text[48];
  agy::formatPercent(b.remaining, pct, sizeof pct);
  if (p == agy::Pace::NotStarted) {
    snprintf(text, sizeof text, "%s  ·  not started", pct);
  } else if (b.resetMinutes >= 0) {
    agy::formatDuration(b.resetMinutes, when, sizeof when);
    snprintf(text, sizeof text, "%s  ·  resets %s", pct, when);
  } else {
    snprintf(text, sizeof text, "%s", pct);
  }
  lv_label_set_text(r.name, name);
  lv_label_set_text(r.value, text);
  lv_obj_align(r.value, LV_ALIGN_TOP_RIGHT, -kMargin, lv_obj_get_y(r.name));

  lv_bar_set_value(r.bar, static_cast<int32_t>(b.remaining * 1000), LV_ANIM_OFF);
  lv_obj_set_style_bg_color(r.bar, colorFor(agy::tint(b, p)), LV_PART_INDICATOR);

  // Where the bar would be if quota went exactly as fast as time.
  float elapsed = agy::elapsedFraction(b);
  if (elapsed < 0) {
    lv_obj_add_flag(r.paceMark, LV_OBJ_FLAG_HIDDEN);
  } else {
    lv_obj_clear_flag(r.paceMark, LV_OBJ_FLAG_HIDDEN);
    int x = static_cast<int>((1 - elapsed) * kContentWidth) - 2;
    if (x < 0) x = 0;
    if (x > kContentWidth - 4) x = kContentWidth - 4;
    lv_obj_set_pos(r.paceMark, x, -6);
  }
}

}  // namespace

void ui_begin() {
  lv_obj_t* screen = lv_scr_act();
  lv_obj_set_style_bg_color(screen, kBackground, 0);
  lv_obj_set_style_bg_opa(screen, LV_OPA_COVER, 0);
  lv_obj_clear_flag(screen, LV_OBJ_FLAG_SCROLLABLE);

  title = makeLabel(screen, &lv_font_montserrat_28, kSecondary);
  lv_obj_set_pos(title, kMargin, 30);

  bigPercent = makeLabel(screen, &lv_font_montserrat_48, kText);
  lv_obj_set_pos(bigPercent, kMargin, 70);
  bigCaption = makeLabel(screen, &lv_font_montserrat_20, kSecondary);

  rows[0] = makeBucketRow(screen, 150);
  rows[1] = makeBucketRow(screen, 230);

  divider = lv_obj_create(screen);
  lv_obj_remove_style_all(divider);
  lv_obj_set_size(divider, kContentWidth, 1);
  lv_obj_set_pos(divider, kMargin, 318);
  lv_obj_set_style_bg_color(divider, kTrack, 0);
  lv_obj_set_style_bg_opa(divider, LV_OPA_COVER, 0);

  for (int i = 0; i < kOtherRows; i++) {
    int y = 338 + i * 40;
    others[i].name = makeLabel(screen, &lv_font_montserrat_20, kText);
    lv_obj_set_pos(others[i].name, kMargin, y);
    others[i].value = makeLabel(screen, &lv_font_montserrat_20, kSecondary);
    lv_obj_align(others[i].value, LV_ALIGN_TOP_RIGHT, -kMargin, y);
  }

  status = makeLabel(screen, &lv_font_montserrat_16, kSecondary);
  lv_obj_align(status, LV_ALIGN_BOTTOM_MID, 0, -28);
}

void ui_show(const agy::Reading& reading, uint32_t nowMs) {
  uint32_t elapsed = nowMs - reading.receivedAtMs;

  if (!reading.ok || reading.groupCount == 0) {
    lv_label_set_text(title, "Antigravity");
    lv_label_set_text(bigPercent, "?%");
    lv_label_set_text(bigCaption, "");
    agy::Bucket none;
    showBucket(rows[0], "", none);
    showBucket(rows[1], "", none);
    lv_obj_add_flag(divider, LV_OBJ_FLAG_HIDDEN);
    for (OtherRow& o : others) {
      lv_label_set_text(o.name, "");
      lv_label_set_text(o.value, "");
    }
    return;
  }

  const agy::Group& main = reading.groups[0];
  agy::Bucket fiveHour = agy::current(main.fiveHour, elapsed);
  agy::Bucket weekly = agy::current(main.weekly, elapsed);

  lv_label_set_text(title, main.name);
  agy::Group now = main;
  now.fiveHour = fiveHour;
  now.weekly = weekly;
  char pct[8];
  const agy::Bucket* tight = agy::tightest(now);
  agy::formatPercent(tight ? tight->remaining : 0, pct, sizeof pct);
  lv_label_set_text(bigPercent, tight ? pct : "?%");
  lv_label_set_text(bigCaption, "left");
  lv_obj_align_to(bigCaption, bigPercent, LV_ALIGN_OUT_RIGHT_BOTTOM, 10, -8);

  showBucket(rows[0], "5-hour", fiveHour);
  showBucket(rows[1], "Weekly", weekly);

  lv_obj_clear_flag(divider, LV_OBJ_FLAG_HIDDEN);
  for (int i = 0; i < kOtherRows; i++) {
    OtherRow& o = others[i];
    int g = i + 1;
    if (g >= reading.groupCount) {
      lv_label_set_text(o.name, "");
      lv_label_set_text(o.value, "");
      continue;
    }
    agy::Group other = reading.groups[g];
    other.fiveHour = agy::current(other.fiveHour, elapsed);
    other.weekly = agy::current(other.weekly, elapsed);
    const agy::Bucket* t = agy::tightest(other);
    char value[32];
    if (!t) {
      snprintf(value, sizeof value, "?%%");
    } else {
      agy::formatPercent(t->remaining, pct, sizeof pct);
      snprintf(value, sizeof value, "%s left", pct);
    }
    lv_label_set_text(o.name, other.name);
    lv_label_set_text(o.value, value);
    lv_obj_align(o.value, LV_ALIGN_TOP_RIGHT, -kMargin, lv_obj_get_y(o.name));
    lv_obj_set_style_text_color(
        o.value, t ? colorFor(agy::tint(*t, agy::pace(*t))) : kSecondary, 0);
  }
}

void ui_set_status(const char* text) { lv_label_set_text(status, text); }
