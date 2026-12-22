# Changelog

## 1.0.0

Use Penalty and MOIPenalty callbacks with the native solver's penalty
library and selection policy.

## 0.3.0

**Breaking change.** Use `Penalty` and `MOIPenalty` for explicit callbacks.
Forward penalty libraries and selection policies to the native model, including
constraints copied from JuMP and XCSP3 sets.

## 0.2.8

Reuse incremental state for fixed sums and eligible scheduling constraints.
Keep full evaluation for unsupported domains. Linear slide windows stop at
the last valid position. Select circular mode explicitly to wrap around.
