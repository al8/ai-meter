#include "power.h"

#include <Arduino.h>
#include <Wire.h>

#define XPOWERS_CHIP_AXP2101
#include <XPowersLib.h>

#include "board.h"

namespace {

XPowersPMU pmu;

}  // namespace

bool power_begin() {
  if (!pmu.begin(Wire, I2C_ADDR_PMU, PIN_I2C_SDA, PIN_I2C_SCL)) return false;
  // Rails and charging as Waveshare's examples set them.
  pmu.setVbusCurrentLimit(XPOWERS_AXP2101_VBUS_CUR_LIM_2000MA);
  pmu.setDC1Voltage(3300);
  pmu.setALDO1Voltage(3300);
  pmu.setALDO2Voltage(3300);
  pmu.setALDO3Voltage(3300);
  pmu.setALDO4Voltage(3300);
  pmu.setPrechargeCurr(XPOWERS_AXP2101_PRECHARGE_50MA);
  pmu.setChargerConstantCurr(XPOWERS_AXP2101_CHG_CUR_500MA);
  pmu.setChargerTerminationCurr(XPOWERS_AXP2101_CHG_ITERM_50MA);
  return true;
}

void power_reset_panel() {
  pmu.enableALDO3();
  delay(100);
  pmu.disableALDO3();
  delay(100);
  pmu.enableALDO3();
  delay(100);
}
