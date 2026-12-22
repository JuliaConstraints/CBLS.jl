# Changelog

## 1.0.0

Use Penalty and MOIPenalty callbacks with the native solver's penalty
library and selection policy.

Carry the XCSP3 adaptations in `CBLSXCSP3Ext` (weak dependency on XCSP3)
instead of the main package: XCSP3 vector sets arrive through `XCSP3CPEExt`,
and penalty selection plus domain preparation dispatch through hooks that
stay inert without the extension. ConstraintProgrammingExtensions remains a
direct dependency on the public 0.8.0 line from General.

## 0.3.0

**Breaking change.** Use `Penalty` and `MOIPenalty` for explicit callbacks.
Forward penalty libraries and selection policies to the native model, including
constraints copied from JuMP and XCSP3 sets.

## 0.2.8

Reuse incremental state for fixed sums and eligible scheduling constraints.
Keep full evaluation for unsupported domains. Linear slide windows stop at
the last valid position. Select circular mode explicitly to wrap around.
