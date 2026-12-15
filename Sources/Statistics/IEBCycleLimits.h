#ifndef IEB_CYCLE_LIMITS_H
#define IEB_CYCLE_LIMITS_H

// Longest unplugged cycle the readers accept. It only rejects corrupt ranges:
// row caps bound memory and work, and Powerlog retention bounds source data.
// Was a hard-coded 10 days, which broke charts and levels for long cycles.
static const double IEBMaximumCycleSeconds = 60.0 * 86400.0;

#endif
