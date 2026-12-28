#pragma once
#include <stdint.h>

// No interface to read samples, select processes, modify system volume or store audio.
typedef struct PlanetMix PlanetMix;
PlanetMix *planetMixStart(uint32_t input, uint32_t output, double sampleRate, int initialPercent);
void planetMixStop(PlanetMix *mix);
void planetMixGain(PlanetMix *mix, int percent);
uint32_t planetMixPeak(PlanetMix *mix);
uint32_t planetMixInput(PlanetMix *mix);
uint32_t planetMixOutput(PlanetMix *mix);
uint32_t planetMixErrors(PlanetMix *mix);
