# ADR 0003: Charts blend normalized components, never raw magnitudes

## Status
Accepted.

## Context
Chart inputs live on wildly different scales: installs in millions,
retention in fractions, ratings in stars. Blending raw values makes the
largest-magnitude signal the only signal, whatever the weights say. Raw
average rating additionally lets two 5-star ratings outrank a proven app.

## Decision
- Each component (decayed install velocity, Bayesian-shrunk rating,
  day-7 retention, update freshness) is min-max normalized to [0, 1]
  across the candidate set before weighting. Velocity is log-scaled
  first so one viral outlier does not compress everyone else to zero.
- Ratings use a Bayesian average with a prior weight of 50 ratings at
  the catalog mean.
- A constant component normalizes to 0.5 for all candidates: no signal,
  no penalty, no division by zero.
- Burst detection is a separate human-review signal, never an input to
  the score.

## Consequences
- Weights mean what they say and can be tuned by product, not by
  whoever chose the units.
- Scores are relative to the candidate set; they are chart positions,
  not absolute quality measures, and are documented as such.
