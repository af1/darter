local LrLogger = import 'LrLogger'

local log = LrLogger('Darter')
log:enable("logfile")

-- Set traceEnabled to true and reload the plug-in for verbose diagnostics.
-- Gate at the call site so normal edits skip formatting as well as file IO.
return { logger = log, traceEnabled = false }
