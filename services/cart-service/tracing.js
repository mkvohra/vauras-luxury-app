// Register the Node auto-instrumentation SDK before Express and other
// instrumented libraries are loaded. The auto-instrumentations package
// supplies a mutually compatible OpenTelemetry 2.x SDK and exporters.
require("@opentelemetry/auto-instrumentations-node/register");
