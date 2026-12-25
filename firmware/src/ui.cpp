#include "ui.h"

#include <lvgl.h>
#include <stdio.h>

#include <initializer_list>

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
const lv_color_t kBlue = lv_color_hex(0x0A84FF);   // a source's shortest limit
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
  lv_obj_t* pillText;  // the label in the top-right pill; nullptr for a logo
  lv_obj_t* logo;      // the summary card's logo; nullptr elsewhere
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

// The summary: the first sources' 5-hour limits as compact cards on top
// (Antigravity, Claude Code, and Codex while it's set up on the Mac), plus
// separate CPU and Memory 2-minute sparkline bubbles underneath.
constexpr int kSummaryCards = 3;
struct Summary {
  lv_obj_t* root;
  lv_obj_t* clock;
  Card cards[kSummaryCards];
  int cardCount;                     // cards made: one per source, up to 3
  int slotSource[kSummaryCards];     // the source each card shows, or -1
  lv_obj_t* emptyCard;               // the hint card while no AI source is set up
  lv_obj_t* cpuCard;
  lv_obj_t* cpuPercent;
  lv_obj_t* cpuChart;
  lv_chart_series_t* cpuSeries;
  lv_obj_t* thermalLabel;  // the thermal state, CPU's big word
  lv_obj_t* memCard;
  lv_obj_t* memPercent;
  lv_obj_t* memPressure;
  lv_obj_t* swapIo;
  lv_obj_t* swapUsed;
  lv_obj_t* swapChart;
  lv_chart_series_t* swapSeries;
  lv_obj_t* status;
};

constexpr int kMaxScreens = 8;
Screen screens[kMaxScreens];
int screenCount = 0;  // source screens; summary and system come before them
Summary summary;

struct SystemScreen {
  lv_obj_t* root;
  lv_obj_t* clock;
  lv_obj_t* cpuCard;
  lv_obj_t* cpuPercent;
  lv_obj_t* cpuChart;
  lv_chart_series_t* cpuSeries;
  lv_obj_t* thermalPill;
  lv_obj_t* thermalLabel;
  lv_obj_t* memCard;
  lv_obj_t* memUsage;
  lv_obj_t* memPressure;
  lv_obj_t* swapIo;
  lv_obj_t* swapChart;
  lv_chart_series_t* swapSeries;
  lv_obj_t* swapUsed;
  lv_obj_t* compressed;
  lv_obj_t* status;
};

SystemScreen systemScreen;
int shown = -1;  // as ui_show_screen numbers them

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

// A label in a rounded grey pill.
lv_obj_t* makePill(lv_obj_t* parent, const char* text) {
  lv_obj_t* pill = makeBox(parent);
  lv_obj_set_size(pill, LV_SIZE_CONTENT, LV_SIZE_CONTENT);
  lv_obj_set_style_bg_color(pill, kPill, 0);
  lv_obj_set_style_bg_opa(pill, LV_OPA_COVER, 0);
  lv_obj_set_style_radius(pill, LV_RADIUS_CIRCLE, 0);
  lv_obj_set_style_pad_hor(pill, 16, 0);
  lv_obj_set_style_pad_ver(pill, 6, 0);
  lv_label_set_text(makeLabel(pill, &lv_font_montserrat_20, kText), text);
  return pill;
}

// A card, named top right by `label` in a pill, or else by `logo`.
Card makeCard(lv_obj_t* screen, int y, const char* label, const lv_img_dsc_t* logo, lv_color_t color) {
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

  c.pillText = nullptr;
  c.logo = nullptr;
  if (label) {
    lv_obj_t* pill = makePill(c.box, label);
    lv_obj_align(pill, LV_ALIGN_TOP_RIGHT, -20, 22);
    c.pillText = lv_obj_get_child(pill, 0);
  } else {
    lv_obj_t* img = lv_img_create(c.box);
    lv_img_set_src(img, logo);
    lv_obj_align(img, LV_ALIGN_TOP_RIGHT, -kCardPad, 18);
  }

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

// Compact AI card for the revamped Summary screen (432x92): keeps the same
// visual grammar as makeCard (big % left, logo top-right, full-width glowing
// bar + pace marker, reset / conditional Week % line).
Card makeSummaryAiCard(lv_obj_t* screen, int y, const lv_img_dsc_t* logo, lv_color_t color) {
  constexpr int kCompactH = 92;
  constexpr int kCompactBarH = 8;
  Card c;
  c.color = color;
  c.box = makeBox(screen);
  lv_obj_set_size(c.box, kCardWidth, kCompactH);
  lv_obj_set_pos(c.box, kMargin, y);
  lv_obj_set_style_bg_color(c.box, kCard, 0);
  lv_obj_set_style_bg_opa(c.box, LV_OPA_COVER, 0);
  lv_obj_set_style_radius(c.box, 22, 0);

  c.percent = makeLabel(c.box, &lv_font_montserrat_36, kText);
  lv_obj_set_pos(c.percent, kCardPad, 14);

  c.resets = makeLabel(c.box, &lv_font_montserrat_22, lv_color_hex(0xC7C7CC));
  lv_label_set_recolor(c.resets, true);
  lv_label_set_long_mode(c.resets, LV_LABEL_LONG_DOT);
  lv_obj_set_width(c.resets, 244);
  lv_obj_set_pos(c.resets, 126, 22);

  lv_obj_t* img = lv_img_create(c.box);
  lv_img_set_src(img, logo);
  lv_img_set_zoom(img, 160);  // ~62.5% of 48x44 -> ~30x28 px
  lv_img_set_antialias(img, true);
  lv_obj_align(img, LV_ALIGN_TOP_RIGHT, -18, 8);
  c.logo = img;
  c.pillText = nullptr;

  c.bar = lv_bar_create(c.box);
  lv_obj_set_size(c.bar, kBarWidth, kCompactBarH);
  lv_obj_set_pos(c.bar, kCardPad, 66);
  lv_bar_set_range(c.bar, 0, 1000);
  lv_obj_set_style_bg_color(c.bar, kTrack, LV_PART_MAIN);
  lv_obj_set_style_bg_opa(c.bar, LV_OPA_COVER, LV_PART_MAIN);
  lv_obj_set_style_radius(c.bar, kCompactBarH / 2, LV_PART_MAIN);
  lv_obj_set_style_radius(c.bar, kCompactBarH / 2, LV_PART_INDICATOR);
  lv_obj_set_style_shadow_width(c.bar, 18, LV_PART_INDICATOR);
  lv_obj_set_style_shadow_opa(c.bar, LV_OPA_60, LV_PART_INDICATOR);
  lv_obj_set_style_anim_time(c.bar, 0, 0);
  lv_obj_add_flag(c.bar, LV_OBJ_FLAG_OVERFLOW_VISIBLE);

  c.paceMark = makeBox(c.bar);
  lv_obj_set_size(c.paceMark, 3, kCompactBarH + 8);
  lv_obj_set_style_bg_color(c.paceMark, kText, 0);
  lv_obj_set_style_bg_opa(c.paceMark, LV_OPA_80, 0);
  lv_obj_set_style_radius(c.paceMark, 2, 0);

  return c;
}

// `normal` is the colour when nothing needs attention.
lv_color_t barColor(lv_color_t normal, const aimeter::Bucket& b, aimeter::Pace p) {
  switch (aimeter::tint(b, p)) {
    case aimeter::Tint::Red: return kRed;
    case aimeter::Tint::Amber: return kAmber;
    default: return normal;
  }
}

// Names a source screen's card after a limit's window ("5-hour", "Weekly",
// "30-day") and gives it its healthy colour: blue for the source's shortest
// limit, else green, as in the Mac's panel.
void setCardWindow(Card& c, int32_t windowMinutes, int32_t shortest) {
  if (c.pillText) {
    char name[16];
    aimeter::formatWindow(windowMinutes, name, sizeof name);
    lv_label_set_text(c.pillText, name);
  }
  c.color = windowMinutes == shortest ? kBlue : kGreen;
}

// Both cards, 5-hour on top and weekly below: the usual layout, and the one
// shown before a first reading.
void showTwoCards(Screen& s, int32_t shortest = 300) {
  setCardWindow(s.fiveHour, 300, shortest);
  setCardWindow(s.weekly, 7 * 24 * 60, shortest);
  lv_obj_clear_flag(s.weekly.box, LV_OBJ_FLAG_HIDDEN);
}

void showCard(Card& c, const aimeter::Bucket* b) {
  if (!b || !b->present) {
    lv_label_set_text(c.percent, "--");
    lv_bar_set_value(c.bar, 0, LV_ANIM_OFF);
    lv_obj_add_flag(c.paceMark, LV_OBJ_FLAG_HIDDEN);
    lv_label_set_text(c.resets, "");
    return;
  }

  aimeter::Pace p = aimeter::pace(*b);
  char pct[8];
  aimeter::formatPercent(b->remaining, pct, sizeof pct);
  lv_label_set_text(c.percent, pct);

  lv_color_t color = barColor(c.color, *b, p);
  lv_bar_set_value(c.bar, static_cast<int32_t>(b->remaining * 1000), LV_ANIM_OFF);
  lv_obj_set_style_bg_color(c.bar, color, LV_PART_INDICATOR);
  lv_obj_set_style_shadow_color(c.bar, color, LV_PART_INDICATOR);

  // Where the bar would be if quota went exactly as fast as time. Hidden when
  // used up: with no bar to compare, it only confuses.
  float elapsed = aimeter::elapsedFraction(*b);
  if (elapsed < 0 || p == aimeter::Pace::Exhausted) {
    lv_obj_add_flag(c.paceMark, LV_OBJ_FLAG_HIDDEN);
  } else {
    lv_obj_clear_flag(c.paceMark, LV_OBJ_FLAG_HIDDEN);
    int x = static_cast<int>((1 - elapsed) * kBarWidth) - 1;
    if (x < 0) x = 0;
    if (x > kBarWidth - 3) x = kBarWidth - 3;
    lv_obj_set_pos(c.paceMark, x, -5);
  }

  char when[24], text[48];
  if (b->resetMinutes >= 0) aimeter::formatDuration(b->resetMinutes, when, sizeof when);
  switch (p) {
    case aimeter::Pace::NotStarted:
      snprintf(text, sizeof text, "Not started");
      break;
    case aimeter::Pace::Exhausted:
      snprintf(text, sizeof text, b->resetMinutes >= 0 ? "Used up  •  resets in %s" : "Used up", when);
      break;
    case aimeter::Pace::Ahead:
      snprintf(text, sizeof text, b->resetMinutes >= 0 ? "Ahead of pace  •  resets in %s" : "Ahead of pace", when);
      break;
    case aimeter::Pace::OnPace:
      snprintf(text, sizeof text, "Resets in %s", when);
      break;
    default:
      text[0] = '\0';
  }
  lv_label_set_text(c.resets, text);
}

constexpr int kFirstCardY = 96;
constexpr int kSecondCardY = kFirstCardY + kCardHeight + 14;

lv_obj_t* makeRoot() {
  lv_obj_t* root = lv_obj_create(nullptr);
  lv_obj_set_style_bg_color(root, kBackground, 0);
  lv_obj_set_style_bg_opa(root, LV_OPA_COVER, 0);
  lv_obj_clear_flag(root, LV_OBJ_FLAG_SCROLLABLE);
  return root;
}

// The status line at the bottom, cut short with "..." if it's too long.
lv_obj_t* makeStatus(lv_obj_t* root) {
  lv_obj_t* l = makeLabel(root, &lv_font_montserrat_20, kSecondary);
  lv_label_set_long_mode(l, LV_LABEL_LONG_DOT);
  lv_obj_set_width(l, kCardWidth);
  lv_obj_set_style_text_align(l, LV_TEXT_ALIGN_CENTER, 0);
  lv_obj_align(l, LV_ALIGN_BOTTOM_MID, 0, -24);
  return l;
}

Screen makeScreen(const SourceInfo& source) {
  Screen s;
  s.root = makeRoot();

  lv_obj_t* header = makeRow(s.root, 18);
  lv_obj_align(header, LV_ALIGN_TOP_MID, 0, 22);
  lv_img_set_src(lv_img_create(header), source.logo);
  s.clock = makeLabel(header, &lv_font_montserrat_48, kText);

  s.fiveHour = makeCard(s.root, kFirstCardY, "5-hour", nullptr, kBlue);
  s.weekly = makeCard(s.root, kSecondCardY, "Weekly", nullptr, kGreen);

  s.status = makeStatus(s.root);
  return s;
}

constexpr uint32_t kSummaryAiStaleMs = 5u * 60u * 1000u;

// `limit` is the card's limit: the 5-hour one, or the only one of a source
// without it. `weekly` shows only when it's ahead of pace or used up, in the
// colour of its bar on the source's screen.
void showSummaryCard(Card& c, const aimeter::Bucket* limit, const aimeter::Bucket* weekly, bool stale) {
  showCard(c, limit);
  lv_obj_set_style_opa(c.box, stale ? LV_OPA_40 : LV_OPA_COVER, 0);
  if (!limit || !limit->present) return;
  // Re-centre the compact 22 px pace marker on the 14 px bar.
  if (!lv_obj_has_flag(c.paceMark, LV_OBJ_FLAG_HIDDEN)) {
    lv_obj_set_y(c.paceMark, -4);
  }
  // Compact 20 pt inline detail next to the percentage.
  aimeter::Pace p = aimeter::pace(*limit);
  char dur[16] = "";
  if (limit->resetMinutes >= 0) aimeter::formatDuration(limit->resetMinutes, dur, sizeof dur);
  aimeter::Pace wkPace = weekly && weekly->present ? aimeter::pace(*weekly) : aimeter::Pace::Unknown;
  bool showWk = wkPace == aimeter::Pace::Ahead || wkPace == aimeter::Pace::Exhausted;
  char sub[64] = "";
  switch (p) {
    case aimeter::Pace::NotStarted:
      snprintf(sub, sizeof sub, "Not started");
      break;
    case aimeter::Pace::Exhausted:
      if (dur[0]) snprintf(sub, sizeof sub, "Used up • %s", dur);
      else snprintf(sub, sizeof sub, "Used up");
      break;
    case aimeter::Pace::Ahead:
      if (dur[0]) snprintf(sub, sizeof sub, "Ahead • %s", dur);
      else snprintf(sub, sizeof sub, "Ahead");
      break;
    case aimeter::Pace::OnPace:
      if (dur[0]) snprintf(sub, sizeof sub, showWk ? "%s" : "Resets in %s", dur);
      break;
    case aimeter::Pace::Unknown:
      break;
  }
  if (showWk) {
    char wkPct[8], combined[80];
    aimeter::formatPercent(weekly->remaining, wkPct, sizeof wkPct);
    unsigned rgb = lv_color_to32(barColor(kGreen, *weekly, wkPace)) & 0xFFFFFF;
    if (sub[0]) snprintf(combined, sizeof combined, "#%06X Week %s# • %s", rgb, wkPct, sub);
    else snprintf(combined, sizeof combined, "#%06X Week %s#", rgb, wkPct);
    lv_label_set_text(c.resets, combined);
  } else {
    lv_label_set_text(c.resets, sub);
  }
}

lv_obj_t* makeSparkline(lv_obj_t* parent, int x, int y, int w, int h, bool midline, lv_chart_series_t** seriesOut);

// Lays the summary out for `cards` AI cards (docs/mockups/summary-screen.html).
// Three: 80 px cards at 74, 162 and 250, and 100 px CPU and Memory bubbles at
// 340, so all fit above the status line. Two: 92 px cards at 80 and 182,
// 138 px bubbles at 286. One, or none (the hint card in its place): a 92 px
// card at 80, and 240 px bubbles at 184.
void layoutSummary(int cards) {
  const bool compact = cards >= 3;
  const bool tall = cards <= 1;
  const int cardH = compact ? 80 : 92;
  if (cards == 0) lv_obj_clear_flag(summary.emptyCard, LV_OBJ_FLAG_HIDDEN);
  else lv_obj_add_flag(summary.emptyCard, LV_OBJ_FLAG_HIDDEN);
  const int ys[kSummaryCards] = {compact ? 74 : 80, compact ? 162 : 182, 250};
  for (int i = 0; i < summary.cardCount; i++) {
    Card& c = summary.cards[i];
    if (i >= cards) {
      lv_obj_add_flag(c.box, LV_OBJ_FLAG_HIDDEN);
      continue;
    }
    lv_obj_clear_flag(c.box, LV_OBJ_FLAG_HIDDEN);
    lv_obj_set_pos(c.box, kMargin, ys[i]);
    lv_obj_set_height(c.box, cardH);
    lv_obj_set_y(c.percent, compact ? 10 : 14);
    lv_obj_set_y(c.resets, compact ? 18 : 22);
    lv_obj_set_y(c.bar, compact ? 58 : 66);
    if (c.logo) lv_obj_align(c.logo, LV_ALIGN_TOP_RIGHT, -18, compact ? 4 : 8);
  }

  const int bubbleY = compact ? 340 : (tall ? 184 : 286);
  const int bubbleH = compact ? 100 : (tall ? 240 : 138);
  const int sparkH = bubbleH - 42;
  const int wordY = compact ? 32 : (tall ? 96 : 52);
  const int edge = compact ? 9 : 12;  // the top and bottom rows' inset
  for (lv_obj_t* box : {summary.cpuCard, summary.memCard}) {
    lv_obj_set_y(box, bubbleY);
    lv_obj_set_height(box, bubbleH);
  }
  for (lv_obj_t* chart : {summary.cpuChart, summary.swapChart}) {
    lv_obj_set_pos(chart, 0, bubbleH - sparkH);
    lv_obj_set_height(chart, sparkH);
  }
  lv_obj_set_y(summary.thermalLabel, wordY);
  lv_obj_set_y(summary.memPressure, wordY);
  lv_obj_align(summary.cpuPercent, LV_ALIGN_TOP_RIGHT, -16, edge);
  lv_obj_align(summary.memPercent, LV_ALIGN_TOP_RIGHT, -16, edge);
  lv_obj_align(summary.swapIo, LV_ALIGN_BOTTOM_LEFT, 16, -edge);
  lv_obj_align(summary.swapUsed, LV_ALIGN_BOTTOM_RIGHT, -16, -edge);
  for (lv_obj_t* box : {summary.cpuCard, summary.memCard}) {
    lv_obj_t* title = lv_obj_get_child(box, 1);  // after the sparkline
    lv_obj_set_y(title, edge);
  }
}

void makeSummary() {
  constexpr int kBubbleW = 210;
  constexpr int kBubbleH = 138;
  constexpr int kBubbleY = 286;
  constexpr int kSparkH = 96;

  summary.root = makeRoot();

  summary.clock = makeLabel(summary.root, &lv_font_montserrat_48, kText);
  lv_obj_align(summary.clock, LV_ALIGN_TOP_MID, 0, 18);

  summary.cardCount = screenCount < kSummaryCards ? screenCount : kSummaryCards;
  for (int i = 0; i < summary.cardCount; i++) {
    summary.cards[i] = makeSummaryAiCard(summary.root, 80, kSources[i]->logo, kBlue);
    summary.slotSource[i] = -1;
  }

  // In the first card's place while no AI source is set up on the Mac.
  summary.emptyCard = makeBox(summary.root);
  lv_obj_set_size(summary.emptyCard, kCardWidth, 92);
  lv_obj_set_pos(summary.emptyCard, kMargin, 80);
  lv_obj_set_style_bg_color(summary.emptyCard, kCard, 0);
  lv_obj_set_style_bg_opa(summary.emptyCard, LV_OPA_COVER, 0);
  lv_obj_set_style_radius(summary.emptyCard, 22, 0);
  lv_obj_t* emptyTitle = makeLabel(summary.emptyCard, &lv_font_montserrat_22, kSecondary);
  lv_label_set_text(emptyTitle, "No AI tools on the Mac");
  lv_obj_set_pos(emptyTitle, kCardPad, 20);
  lv_obj_t* emptyHint = makeLabel(summary.emptyCard, &lv_font_montserrat_16, lv_color_hex(0x6E6E73));
  lv_label_set_text(emptyHint, "Antigravity, Claude Code or Codex");
  lv_obj_set_pos(emptyHint, kCardPad, 54);

  // --- Left Bottom Bubble: CPU + Full-Bleed 2m Sparkline Backdrop ---
  lv_obj_t* cpuBox = makeBox(summary.root);
  summary.cpuCard = cpuBox;
  lv_obj_set_size(cpuBox, kBubbleW, kBubbleH);
  lv_obj_set_pos(cpuBox, kMargin, kBubbleY);
  lv_obj_set_style_bg_color(cpuBox, kCard, 0);
  lv_obj_set_style_bg_opa(cpuBox, LV_OPA_COVER, 0);
  lv_obj_set_style_radius(cpuBox, 22, 0);
  lv_obj_set_style_clip_corner(cpuBox, true, 0);
  lv_obj_set_style_border_width(cpuBox, 2, 0);
  lv_obj_set_style_border_opa(cpuBox, LV_OPA_TRANSP, 0);

  summary.cpuChart = makeSparkline(cpuBox, 0, kBubbleH - kSparkH, kBubbleW, kSparkH, false, &summary.cpuSeries);
  lv_obj_set_style_line_width(summary.cpuChart, 2, LV_PART_ITEMS);
  lv_obj_set_style_line_opa(summary.cpuChart, LV_OPA_60, LV_PART_ITEMS);

  lv_obj_t* cpuTitle = makeLabel(cpuBox, &lv_font_montserrat_16, kSecondary);
  lv_label_set_text(cpuTitle, "CPU");
  lv_obj_set_pos(cpuTitle, 16, 12);

  // Laid out like the Memory card: CPU % small at the top right, the
  // thermal state as the big word.
  summary.cpuPercent = makeLabel(cpuBox, &lv_font_montserrat_16, lv_color_hex(0xE5E5EA));
  lv_label_set_text(summary.cpuPercent, "--%");
  lv_obj_align(summary.cpuPercent, LV_ALIGN_TOP_RIGHT, -16, 12);

  summary.thermalLabel = makeLabel(cpuBox, &lv_font_montserrat_28, kText);
  lv_label_set_text(summary.thermalLabel, "--");
  lv_obj_set_pos(summary.thermalLabel, 16, 52);

  // --- Right Bottom Bubble: Memory Pressure + Full-Bleed 2m Sparkline Backdrop ---
  lv_obj_t* memBox = makeBox(summary.root);
  summary.memCard = memBox;
  lv_obj_set_size(memBox, kBubbleW, kBubbleH);
  lv_obj_set_pos(memBox, kMargin + kBubbleW + 12, kBubbleY);
  lv_obj_set_style_bg_color(memBox, kCard, 0);
  lv_obj_set_style_bg_opa(memBox, LV_OPA_COVER, 0);
  lv_obj_set_style_radius(memBox, 22, 0);
  lv_obj_set_style_clip_corner(memBox, true, 0);
  lv_obj_set_style_border_width(memBox, 2, 0);
  lv_obj_set_style_border_opa(memBox, LV_OPA_TRANSP, 0);

  summary.swapChart = makeSparkline(memBox, 0, kBubbleH - kSparkH, kBubbleW, kSparkH, false, &summary.swapSeries);
  lv_obj_set_style_line_width(summary.swapChart, 2, LV_PART_ITEMS);
  lv_obj_set_style_line_opa(summary.swapChart, LV_OPA_60, LV_PART_ITEMS);

  lv_obj_t* memTitle = makeLabel(memBox, &lv_font_montserrat_16, kSecondary);
  lv_label_set_text(memTitle, "MEMORY");
  lv_obj_set_pos(memTitle, 16, 12);

  summary.memPercent = makeLabel(memBox, &lv_font_montserrat_16, lv_color_hex(0xE5E5EA));
  lv_label_set_text(summary.memPercent, "--%");
  lv_obj_align(summary.memPercent, LV_ALIGN_TOP_RIGHT, -16, 12);

  summary.memPressure = makeLabel(memBox, &lv_font_montserrat_28, kText);
  lv_label_set_text(summary.memPressure, "--");
  lv_obj_set_pos(summary.memPressure, 16, 52);

  summary.swapIo = makeLabel(memBox, &lv_font_montserrat_16, lv_color_hex(0xE5E5EA));
  lv_label_set_text(summary.swapIo, "--");
  lv_obj_align(summary.swapIo, LV_ALIGN_BOTTOM_LEFT, 16, -12);

  summary.swapUsed = makeLabel(memBox, &lv_font_montserrat_16, lv_color_hex(0xE5E5EA));
  lv_label_set_text(summary.swapUsed, "");
  lv_obj_align(summary.swapUsed, LV_ALIGN_BOTTOM_RIGHT, -16, -12);

  summary.status = makeStatus(summary.root);
  lv_obj_align(summary.status, LV_ALIGN_BOTTOM_MID, 0, -16);
  layoutSummary(0);
  lv_obj_add_flag(summary.emptyCard, LV_OBJ_FLAG_HIDDEN);
}

lv_color_t systemTintColor(aimeter::SystemTint t) {
  switch (t) {
    case aimeter::SystemTint::Blue: return kBlue;
    case aimeter::SystemTint::Amber: return kAmber;
    case aimeter::SystemTint::Red: return kRed;
    default: return kGreen;
  }
}

lv_obj_t* makeSparkline(lv_obj_t* parent, int x, int y, int w, int h, bool midline, lv_chart_series_t** seriesOut) {
  lv_obj_t* chart = lv_chart_create(parent);
  lv_obj_set_pos(chart, x, y);
  lv_obj_set_size(chart, w, h);
  lv_chart_set_type(chart, LV_CHART_TYPE_LINE);
  lv_chart_set_point_count(chart, aimeter::kSystemHistoryLen);
  lv_chart_set_range(chart, LV_CHART_AXIS_PRIMARY_Y, 0, 100);
  lv_chart_set_div_line_count(chart, midline ? 3 : 0, 0);
  lv_chart_set_update_mode(chart, LV_CHART_UPDATE_MODE_SHIFT);
  lv_obj_set_style_bg_opa(chart, LV_OPA_TRANSP, LV_PART_MAIN);
  lv_obj_set_style_border_width(chart, 0, LV_PART_MAIN);
  lv_obj_set_style_pad_all(chart, 0, LV_PART_MAIN);
  lv_obj_set_style_line_color(chart, kTrack, LV_PART_MAIN);
  lv_obj_set_style_line_width(chart, 1, LV_PART_MAIN);
  lv_obj_set_style_line_width(chart, 3, LV_PART_ITEMS);
  lv_obj_set_style_size(chart, 0, LV_PART_INDICATOR);  // smooth line, no dots
  lv_obj_clear_flag(chart, LV_OBJ_FLAG_SCROLLABLE);
  lv_obj_clear_flag(chart, LV_OBJ_FLAG_CLICKABLE);
  *seriesOut = lv_chart_add_series(chart, kGreen, LV_CHART_AXIS_PRIMARY_Y);
  lv_chart_set_all_value(chart, *seriesOut, LV_CHART_POINT_NONE);
  return chart;
}

void makeSystemScreen() {
  constexpr int kSparkX = kCardWidth - kCardPad - 192;  // 216: aligns both 192 px sparklines
  constexpr int kSparkW = 192;

  systemScreen.root = makeRoot();

  lv_obj_t* header = makeRow(systemScreen.root, 18);
  lv_obj_align(header, LV_ALIGN_TOP_MID, 0, 22);
  makePill(header, "Mac");
  systemScreen.clock = makeLabel(header, &lv_font_montserrat_48, kText);

  // --- Top Card: CPU Utilization + 2m Sparkline + Thermal ---
  lv_obj_t* cpuBox = makeBox(systemScreen.root);
  systemScreen.cpuCard = cpuBox;
  lv_obj_set_size(cpuBox, kCardWidth, kCardHeight);
  lv_obj_set_pos(cpuBox, kMargin, kFirstCardY);
  lv_obj_set_style_bg_color(cpuBox, kCard, 0);
  lv_obj_set_style_bg_opa(cpuBox, LV_OPA_COVER, 0);
  lv_obj_set_style_radius(cpuBox, 28, 0);
  lv_obj_set_style_border_width(cpuBox, 2, 0);
  lv_obj_set_style_border_opa(cpuBox, LV_OPA_TRANSP, 0);

  lv_obj_t* cpuTitle = makeLabel(cpuBox, &lv_font_montserrat_16, kSecondary);
  lv_label_set_text(cpuTitle, "CPU");
  lv_obj_set_pos(cpuTitle, kCardPad, 14);

  systemScreen.cpuPercent = makeLabel(cpuBox, &lv_font_montserrat_48, kText);
  lv_label_set_text(systemScreen.cpuPercent, "--%");
  lv_obj_set_pos(systemScreen.cpuPercent, kCardPad, 36);

  systemScreen.cpuChart = makeSparkline(cpuBox, kSparkX, 18, kSparkW, 68, true, &systemScreen.cpuSeries);

  systemScreen.thermalPill = makeBox(cpuBox);
  lv_obj_set_size(systemScreen.thermalPill, LV_SIZE_CONTENT, LV_SIZE_CONTENT);
  lv_obj_set_style_bg_color(systemScreen.thermalPill, kPill, 0);
  lv_obj_set_style_bg_opa(systemScreen.thermalPill, LV_OPA_COVER, 0);
  lv_obj_set_style_radius(systemScreen.thermalPill, LV_RADIUS_CIRCLE, 0);
  lv_obj_set_style_pad_hor(systemScreen.thermalPill, 14, 0);
  lv_obj_set_style_pad_ver(systemScreen.thermalPill, 5, 0);
  lv_obj_set_pos(systemScreen.thermalPill, kCardPad, 104);
  systemScreen.thermalLabel = makeLabel(systemScreen.thermalPill, &lv_font_montserrat_16, kGreen);
  lv_label_set_text(systemScreen.thermalLabel, "Thermal: --");

  lv_obj_t* windowLabel = makeLabel(cpuBox, &lv_font_montserrat_16, kSecondary);
  lv_label_set_text(windowLabel, "Last 2m");
  lv_obj_align(windowLabel, LV_ALIGN_BOTTOM_RIGHT, -kCardPad, -18);

  // --- Bottom Card: Memory Pressure + Swap I/O 2m Sparkline ---
  lv_obj_t* memBox = makeBox(systemScreen.root);
  systemScreen.memCard = memBox;
  lv_obj_set_size(memBox, kCardWidth, kCardHeight);
  lv_obj_set_pos(memBox, kMargin, kSecondCardY);
  lv_obj_set_style_bg_color(memBox, kCard, 0);
  lv_obj_set_style_bg_opa(memBox, LV_OPA_COVER, 0);
  lv_obj_set_style_radius(memBox, 28, 0);
  lv_obj_set_style_border_width(memBox, 2, 0);
  lv_obj_set_style_border_opa(memBox, LV_OPA_TRANSP, 0);

  lv_obj_t* memTitle = makeLabel(memBox, &lv_font_montserrat_16, kSecondary);
  lv_label_set_text(memTitle, "MEMORY");
  lv_obj_set_pos(memTitle, kCardPad, 14);

  systemScreen.memUsage = makeLabel(memBox, &lv_font_montserrat_16, kSecondary);
  lv_label_set_recolor(systemScreen.memUsage, true);
  lv_label_set_text(systemScreen.memUsage, "--/-- GB");
  lv_obj_align(systemScreen.memUsage, LV_ALIGN_TOP_RIGHT, -kCardPad, 14);

  systemScreen.memPressure = makeLabel(memBox, &lv_font_montserrat_28, kText);
  lv_label_set_text(systemScreen.memPressure, "--");
  lv_obj_set_pos(systemScreen.memPressure, kCardPad, 40);

  systemScreen.swapIo = makeLabel(memBox, &lv_font_montserrat_16, kSecondary);
  lv_label_set_recolor(systemScreen.swapIo, true);
  lv_label_set_text(systemScreen.swapIo, "Swap I/O  •  #E5E5EA --#");
  lv_obj_set_pos(systemScreen.swapIo, kCardPad, 78);

  systemScreen.swapChart = makeSparkline(memBox, kSparkX, 38, kSparkW, 56, false, &systemScreen.swapSeries);

  systemScreen.swapUsed = makeLabel(memBox, &lv_font_montserrat_16, kSecondary);
  lv_label_set_recolor(systemScreen.swapUsed, true);
  lv_label_set_text(systemScreen.swapUsed, "Swap #E5E5EA --#");
  lv_obj_set_pos(systemScreen.swapUsed, kCardPad, 112);

  systemScreen.compressed = makeLabel(memBox, &lv_font_montserrat_16, kSecondary);
  lv_label_set_recolor(systemScreen.compressed, true);
  lv_label_set_text(systemScreen.compressed, "Compressed #E5E5EA --#");
  lv_obj_align(systemScreen.compressed, LV_ALIGN_BOTTOM_RIGHT, -kCardPad, -16);

  systemScreen.status = makeStatus(systemScreen.root);
}

bool validSource(int source) { return source >= 0 && source < screenCount; }

lv_obj_t* rootOf(int screen) {
  if (screen == kSummaryScreen) return summary.root;
  if (screen == kSystemScreen) return systemScreen.root;
  return screens[screen - kFirstSourceScreen].root;
}

}  // namespace

void ui_begin() {
  screenCount = kSourceCount < kMaxScreens ? kSourceCount : kMaxScreens;
  for (int i = 0; i < screenCount; i++) screens[i] = makeScreen(*kSources[i]);
  makeSummary();
  makeSystemScreen();
}

int ui_screen_count() { return screenCount + kFirstSourceScreen; }

void ui_show(int source, const aimeter::Reading& reading, uint32_t nowMs) {
  if (!validSource(source)) return;
  Screen& s = screens[source];
  Card* onSummary = nullptr;
  for (int k = 0; k < summary.cardCount; k++) {
    if (summary.slotSource[k] == source) onSummary = &summary.cards[k];
  }
  if (!reading.ok || reading.groupCount == 0) {
    showTwoCards(s);
    showCard(s.fiveHour, nullptr);
    showCard(s.weekly, nullptr);
    if (onSummary) {
      showCard(*onSummary, nullptr);
      lv_obj_set_style_opa(onSummary->box, LV_OPA_40, 0);
    }
    return;
  }
  // Only the first group: the Mac puts the menu bar's group (Gemini) there.
  uint32_t elapsed = nowMs - reading.receivedAtMs;
  const aimeter::Group& group = reading.groups[0];
  if (!group.fiveHour.present && !group.weekly.present && group.other.present) {
    // One limit of another length (Codex's Free plan: 30 days), alone in
    // the top card.
    aimeter::Bucket other = aimeter::current(group.other, elapsed);
    setCardWindow(s.fiveHour, other.windowMinutes, aimeter::shortestWindow(group));
    showCard(s.fiveHour, &other);
    lv_obj_add_flag(s.weekly.box, LV_OBJ_FLAG_HIDDEN);
    if (onSummary) showSummaryCard(*onSummary, &other, nullptr, elapsed > kSummaryAiStaleMs);
    return;
  }
  showTwoCards(s, aimeter::shortestWindow(group));
  aimeter::Bucket fiveHour = aimeter::current(reading.groups[0].fiveHour, elapsed);
  aimeter::Bucket weekly = aimeter::current(reading.groups[0].weekly, elapsed);
  showCard(s.fiveHour, &fiveHour);
  showCard(s.weekly, &weekly);
  if (onSummary) showSummaryCard(*onSummary, &fiveHour, &weekly, elapsed > kSummaryAiStaleMs);
}

void ui_show_system(const aimeter::SystemMetrics* metrics, const aimeter::SystemHistory& history) {
  if (!metrics) {
    lv_label_set_text(systemScreen.cpuPercent, "--%");
    lv_label_set_text(systemScreen.thermalLabel, "Thermal: --");
    lv_obj_set_style_text_color(systemScreen.thermalLabel, kSecondary, 0);
    lv_obj_set_style_bg_color(systemScreen.thermalPill, kPill, 0);
    lv_obj_set_style_border_opa(systemScreen.cpuCard, LV_OPA_TRANSP, 0);
    lv_label_set_text(systemScreen.memUsage, "--/-- GB");
    lv_label_set_text(systemScreen.memPressure, "--");
    lv_obj_set_style_text_color(systemScreen.memPressure, kSecondary, 0);
    lv_label_set_text(systemScreen.swapIo, "Swap I/O  •  #E5E5EA --#");
    lv_label_set_text(systemScreen.swapUsed, "Swap #E5E5EA --#");
    lv_label_set_text(systemScreen.compressed, "Compressed #E5E5EA --#");
    lv_obj_set_style_border_opa(systemScreen.memCard, LV_OPA_TRANSP, 0);
    lv_chart_set_all_value(systemScreen.cpuChart, systemScreen.cpuSeries, LV_CHART_POINT_NONE);
    lv_chart_set_all_value(systemScreen.swapChart, systemScreen.swapSeries, LV_CHART_POINT_NONE);

    // Summary bubbles
    lv_label_set_text(summary.cpuPercent, "?%");
    lv_label_set_text(summary.thermalLabel, "Unknown");
    lv_obj_set_style_text_color(summary.thermalLabel, kSecondary, 0);
    lv_obj_set_style_border_opa(summary.cpuCard, LV_OPA_TRANSP, 0);
    lv_obj_set_style_opa(summary.cpuCard, LV_OPA_40, 0);
    lv_label_set_text(summary.memPercent, "?%");
    lv_label_set_text(summary.memPressure, "Unknown");
    lv_obj_set_style_text_color(summary.memPressure, kSecondary, 0);
    lv_label_set_text(summary.swapIo, "? MB/s");
    lv_label_set_text(summary.swapUsed, "");
    lv_obj_set_style_border_opa(summary.memCard, LV_OPA_TRANSP, 0);
    lv_obj_set_style_opa(summary.memCard, LV_OPA_40, 0);
    lv_chart_set_all_value(summary.cpuChart, summary.cpuSeries, LV_CHART_POINT_NONE);
    lv_chart_set_all_value(summary.swapChart, summary.swapSeries, LV_CHART_POINT_NONE);
    return;
  }

  lv_obj_set_style_opa(summary.cpuCard, LV_OPA_COVER, 0);
  lv_obj_set_style_opa(summary.memCard, LV_OPA_COVER, 0);

  char buf[64];
  snprintf(buf, sizeof buf, "%u%%", unsigned(metrics->cpu));
  lv_label_set_text(systemScreen.cpuPercent, buf);

  lv_color_t cpuCol = systemTintColor(aimeter::cpuTint(metrics->cpu, metrics->thermal));
  lv_color_t thCol = systemTintColor(aimeter::thermalTint(metrics->thermal));
  lv_color_t mpCol = systemTintColor(aimeter::memPressureTint(metrics->memPressure));

  snprintf(buf, sizeof buf, "Thermal: %s", aimeter::thermalName(metrics->thermal));
  lv_label_set_text(systemScreen.thermalLabel, buf);
  lv_obj_set_style_text_color(systemScreen.thermalLabel, thCol, 0);
  if (metrics->thermal >= 1) {
    lv_obj_set_style_bg_color(systemScreen.thermalPill, lv_color_mix(thCol, kCard, 48), 0);
    lv_obj_set_style_border_color(systemScreen.cpuCard, thCol, 0);
    lv_obj_set_style_border_opa(systemScreen.cpuCard, LV_OPA_60, 0);
  } else {
    lv_obj_set_style_bg_color(systemScreen.thermalPill, kPill, 0);
    lv_obj_set_style_border_opa(systemScreen.cpuCard, LV_OPA_TRANSP, 0);
  }

  char usedStr[16], totStr[16], swapStr[16], ioStr[20];
  aimeter::formatTenths(metrics->memUsedTenths, false, usedStr, sizeof usedStr);
  aimeter::formatTenths(metrics->memTotalTenths, true, totStr, sizeof totStr);
  aimeter::formatTenths(metrics->swapUsedTenths, false, swapStr, sizeof swapStr);
  aimeter::formatSwapIo(metrics->swapIoTenths, ioStr, sizeof ioStr);

  snprintf(buf, sizeof buf, "%s/%s GB  •  #E5E5EA %u%%#", usedStr, totStr, unsigned(metrics->memPercent));
  lv_label_set_text(systemScreen.memUsage, buf);

  lv_label_set_text(systemScreen.memPressure, aimeter::memPressureName(metrics->memPressure));
  lv_obj_set_style_text_color(systemScreen.memPressure, mpCol, 0);

  const char* ioHex = metrics->swapIoTenths >= 10 ? "FFFFFF" : "E5E5EA";
  snprintf(buf, sizeof buf, "Swap I/O  •  #%s %s#", ioHex, ioStr);
  lv_label_set_text(systemScreen.swapIo, buf);

  snprintf(buf, sizeof buf, "Swap #E5E5EA %s GB#", swapStr);
  lv_label_set_text(systemScreen.swapUsed, buf);
  snprintf(buf, sizeof buf, "Compressed #E5E5EA %u%%#", unsigned(metrics->compressedPercent));
  lv_label_set_text(systemScreen.compressed, buf);

  if (metrics->memPressure >= 1) {
    lv_obj_set_style_border_color(systemScreen.memCard, mpCol, 0);
    lv_obj_set_style_border_opa(systemScreen.memCard, LV_OPA_60, 0);
  } else {
    lv_obj_set_style_border_opa(systemScreen.memCard, LV_OPA_TRANSP, 0);
  }

  // Update Summary CPU & Memory bubbles
  snprintf(buf, sizeof buf, "%u%%", unsigned(metrics->cpu));
  lv_label_set_text(summary.cpuPercent, buf);
  lv_label_set_text(summary.thermalLabel, aimeter::thermalName(metrics->thermal));
  lv_obj_set_style_text_color(summary.thermalLabel, thCol, 0);
  if (metrics->thermal >= 1) {
    lv_obj_set_style_border_color(summary.cpuCard, thCol, 0);
    lv_obj_set_style_border_opa(summary.cpuCard, LV_OPA_60, 0);
  } else {
    lv_obj_set_style_border_opa(summary.cpuCard, LV_OPA_TRANSP, 0);
  }

  snprintf(buf, sizeof buf, "%u%%", unsigned(metrics->memPercent));
  lv_label_set_text(summary.memPercent, buf);
  lv_label_set_text(summary.memPressure, aimeter::memPressureName(metrics->memPressure));
  lv_obj_set_style_text_color(summary.memPressure, mpCol, 0);
  lv_label_set_text(summary.swapIo, ioStr);
  lv_obj_set_style_text_color(summary.swapIo,
                              metrics->swapIoTenths >= 10 ? kText : lv_color_hex(0xE5E5EA), 0);
  if (metrics->memPressure >= 1) {
    snprintf(buf, sizeof buf, "Swap %sG", swapStr);
    lv_label_set_text(summary.swapUsed, buf);
    lv_obj_set_style_border_color(summary.memCard, mpCol, 0);
    lv_obj_set_style_border_opa(summary.memCard, LV_OPA_60, 0);
  } else {
    lv_label_set_text(summary.swapUsed, "");
    lv_obj_set_style_border_opa(summary.memCard, LV_OPA_TRANSP, 0);
  }

  // Update both 2-minute sparklines (System screen + Summary bubbles).
  lv_chart_set_series_color(systemScreen.cpuChart, systemScreen.cpuSeries, cpuCol);
  lv_chart_set_series_color(systemScreen.swapChart, systemScreen.swapSeries, mpCol);
  lv_chart_set_series_color(summary.cpuChart, summary.cpuSeries, cpuCol);
  lv_chart_set_series_color(summary.swapChart, summary.swapSeries, mpCol);

  int n = history.count();
  int pad = aimeter::kSystemHistoryLen - n;
  for (int i = 0; i < aimeter::kSystemHistoryLen; i++) {
    if (i < pad) {
      lv_chart_set_value_by_id(systemScreen.cpuChart, systemScreen.cpuSeries, i, LV_CHART_POINT_NONE);
      lv_chart_set_value_by_id(systemScreen.swapChart, systemScreen.swapSeries, i, LV_CHART_POINT_NONE);
      lv_chart_set_value_by_id(summary.cpuChart, summary.cpuSeries, i, LV_CHART_POINT_NONE);
      lv_chart_set_value_by_id(summary.swapChart, summary.swapSeries, i, LV_CHART_POINT_NONE);
    } else {
      int idx = i - pad;
      uint8_t cVal = history.cpuAt(idx);
      uint8_t sVal = history.swapIoAt(idx);
      lv_chart_set_value_by_id(systemScreen.cpuChart, systemScreen.cpuSeries, i, cVal);
      lv_chart_set_value_by_id(systemScreen.swapChart, systemScreen.swapSeries, i, sVal);
      lv_chart_set_value_by_id(summary.cpuChart, summary.cpuSeries, i, cVal);
      lv_chart_set_value_by_id(summary.swapChart, summary.swapSeries, i, sVal);
    }
  }
  lv_chart_refresh(systemScreen.cpuChart);
  lv_chart_refresh(systemScreen.swapChart);
  lv_chart_refresh(summary.cpuChart);
  lv_chart_refresh(summary.swapChart);
}

void ui_set_clock(const char* text) {
  for (int i = 0; i < screenCount; i++) lv_label_set_text(screens[i].clock, text);
  lv_label_set_text(summary.clock, text);
  lv_label_set_text(systemScreen.clock, text);
}

namespace {
void setStatus(lv_obj_t* label, const char* text, bool problem) {
  lv_label_set_text(label, text ? text : "");
  lv_obj_set_style_text_color(label, problem ? kAmber : kSecondary, 0);
}
}  // namespace

void ui_set_status(int source, const char* text, bool problem) {
  if (validSource(source)) setStatus(screens[source].status, text, problem);
}

void ui_set_summary_status(const char* text, bool problem) { setStatus(summary.status, text, problem); }

void ui_set_summary_system_stale(bool stale) {
  if (!stale) {
    lv_obj_set_style_opa(summary.cpuCard, LV_OPA_COVER, 0);
    lv_obj_set_style_opa(summary.memCard, LV_OPA_COVER, 0);
    return;
  }
  lv_label_set_text(summary.cpuPercent, "?%");
  lv_label_set_text(summary.thermalLabel, "Unknown");
  lv_obj_set_style_text_color(summary.thermalLabel, kSecondary, 0);
  lv_obj_set_style_border_opa(summary.cpuCard, LV_OPA_TRANSP, 0);
  lv_obj_set_style_opa(summary.cpuCard, LV_OPA_40, 0);
  lv_label_set_text(summary.memPercent, "?%");
  lv_label_set_text(summary.memPressure, "Unknown");
  lv_obj_set_style_text_color(summary.memPressure, kSecondary, 0);
  lv_label_set_text(summary.swapIo, "? MB/s");
  lv_label_set_text(summary.swapUsed, "");
  lv_obj_set_style_border_opa(summary.memCard, LV_OPA_TRANSP, 0);
  lv_obj_set_style_opa(summary.memCard, LV_OPA_40, 0);
}

void ui_set_summary_sources(const int* list, int count, bool hint) {
  if (count > summary.cardCount) count = summary.cardCount;
  for (int k = 0; k < summary.cardCount; k++) {
    summary.slotSource[k] = k < count ? list[k] : -1;
    if (k < count && summary.cards[k].logo) lv_img_set_src(summary.cards[k].logo, kSources[list[k]]->logo);
  }
  layoutSummary(count);
  if (!hint) lv_obj_add_flag(summary.emptyCard, LV_OBJ_FLAG_HIDDEN);
}

void ui_set_system_status(const char* text, bool problem) { setStatus(systemScreen.status, text, problem); }

namespace {
lv_obj_t* flashBox = nullptr;
lv_obj_t* flashLabel = nullptr;
lv_timer_t* flashTimer = nullptr;
}  // namespace

void ui_flash(const char* text, uint32_t forMs) {
  if (!flashBox) {
    // On the top layer, so it stays put while screens slide beneath it.
    flashBox = makePill(lv_layer_top(), "");
    flashLabel = lv_obj_get_child(flashBox, 0);
    lv_obj_set_style_text_font(flashLabel, &lv_font_montserrat_28, 0);
    lv_obj_set_style_pad_hor(flashBox, 28, 0);
    lv_obj_set_style_pad_ver(flashBox, 16, 0);
    lv_obj_set_style_bg_opa(flashBox, LV_OPA_90, 0);
    lv_obj_set_style_border_color(flashBox, kSecondary, 0);
    lv_obj_set_style_border_width(flashBox, 1, 0);
    lv_obj_set_style_border_opa(flashBox, LV_OPA_50, 0);
    // Hides the note and waits to be needed again.
    flashTimer = lv_timer_create(
        [](lv_timer_t* t) {
          lv_obj_add_flag(flashBox, LV_OBJ_FLAG_HIDDEN);
          lv_timer_pause(t);
        },
        forMs, nullptr);
    lv_timer_pause(flashTimer);
  }
  if (!text[0]) {
    lv_obj_add_flag(flashBox, LV_OBJ_FLAG_HIDDEN);
    lv_timer_pause(flashTimer);
    return;
  }
  lv_label_set_text(flashLabel, text);
  lv_obj_center(flashBox);
  lv_obj_clear_flag(flashBox, LV_OBJ_FLAG_HIDDEN);
  lv_obj_move_foreground(flashBox);
  lv_timer_set_period(flashTimer, forMs);
  lv_timer_reset(flashTimer);
  lv_timer_resume(flashTimer);
}

void ui_show_pairing_code(const char* name, int32_t code) {
  static lv_obj_t* shade = nullptr;  // dims the screen, and holds the box
  if (shade) {
    lv_obj_del(shade);
    shade = nullptr;
  }
  if (code < 0) return;
  shade = makeBox(lv_layer_top());
  lv_obj_set_size(shade, LV_PCT(100), LV_PCT(100));
  lv_obj_set_style_bg_color(shade, kBackground, 0);
  lv_obj_set_style_bg_opa(shade, LV_OPA_70, 0);

  lv_obj_t* box = makeBox(shade);
  lv_obj_set_size(box, kCardWidth, 252);
  lv_obj_center(box);
  lv_obj_set_style_bg_color(box, kCard, 0);
  lv_obj_set_style_bg_opa(box, LV_OPA_COVER, 0);
  lv_obj_set_style_radius(box, 28, 0);
  lv_obj_set_style_border_color(box, kSecondary, 0);
  lv_obj_set_style_border_width(box, 1, 0);
  lv_obj_set_style_border_opa(box, LV_OPA_50, 0);

  auto line = [box](const lv_font_t* font, lv_color_t color, int y, const char* text) {
    lv_obj_t* l = makeLabel(box, font, color);
    lv_label_set_text(l, text);
    lv_obj_align(l, LV_ALIGN_TOP_MID, 0, y);
    return l;
  };
  line(&lv_font_montserrat_28, kText, 28, "Pair with your Mac");
  line(&lv_font_montserrat_22, lv_color_hex(0xC7C7CC), 66, name);
  char digits[12];
  snprintf(digits, sizeof digits, "%03d %03d", int(code / 1000), int(code % 1000));
  lv_obj_t* number = line(&lv_font_montserrat_48, kText, 114, digits);
  lv_obj_set_style_text_letter_space(number, 4, 0);
  line(&lv_font_montserrat_20, kSecondary, 188, "Type this code on the Mac");
}

void ui_show_screen(int screen, int slide) {
  if (screen < 0 || screen >= ui_screen_count() || screen == shown) return;
  lv_obj_t* root = rootOf(screen);
  if (shown < 0) {
    // The first time: replace LVGL's empty default screen, and free it.
    lv_obj_t* blank = lv_scr_act();
    lv_scr_load(root);
    if (blank) lv_obj_del(blank);
  } else if (slide == kSlideNone) {
    lv_scr_load(root);
  } else {
    // LVGL's MOVE_* name the way both screens move: MOVE_TOP brings the new
    // one up from the bottom.
    lv_scr_load_anim_t anim = slide == kSlideUp     ? LV_SCR_LOAD_ANIM_MOVE_TOP
                              : slide == kSlideDown ? LV_SCR_LOAD_ANIM_MOVE_BOTTOM
                              : slide > 0           ? LV_SCR_LOAD_ANIM_MOVE_LEFT
                                                    : LV_SCR_LOAD_ANIM_MOVE_RIGHT;
    lv_scr_load_anim(root, anim, kSlideMs, 0, false);
  }
  shown = screen;
}
