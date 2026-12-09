// The QMI8658 motion sensor's accelerometer: which way is down.
#pragma once

// Finds the sensor (0x6B, else 0x6A) on the I2C bus power_begin() started,
// and turns its accelerometer on. False when it doesn't answer.
bool imu_begin();

// Acceleration in g along the sensor's own axes. At rest that's gravity,
// pointing up: about 1 g along whichever axis points at the ceiling.
bool imu_read(float& x, float& y, float& z);
