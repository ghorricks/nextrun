// Next-Run: a do-nothing stand-in for std::cout in CannonBall's sound code
// (its warnings would otherwise go down the Next's serial line, and iostream
// makes the Pi program several times bigger).
#pragma once
struct NrNull { template <class T> const NrNull& operator<<(const T&) const { return *this; } };
static const NrNull nr_null = NrNull();
static const int nr_endl = 0;
