// The AXP2101 power chip: the board's supply rails and the panel's reset (its
// ALDO3 rail). Its PWR key is read on GPIO 18 instead (see buttons.h).
#pragma once

// Sets the rails and charging as Waveshare's examples do. False when the chip
// doesn't answer.
bool power_begin();

// The panel has no reset pin: this cycles its ALDO3 supply.
void power_reset_panel();
