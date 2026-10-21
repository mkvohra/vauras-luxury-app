const client = require("prom-client");

const register = new client.Registry();
const serviceName = process.env.SERVICE_NAME || "auth-service";

register.setDefaultLabels({ service_name: serviceName });
client.collectDefaultMetrics({ register });

const requestsTotal = new client.Counter ({
  name: "http_requests_total",
  help: "Total HTTP requests completed by the service.",
  labelNames: ["method", "route", "status_code"],
  registers: [register],
});

const httpErrorsTotal = new client.Counter ({
  name: "http_errors_total",
  help: "Total HTTP responses with 4xx or 5xx status code.",
  labelNames: ["method", "route", "status_code", "error_type"],
  registers: [register]
});

const requestDuration = new client.Histogram({
  name: "http_request_duration_seconds",
  help: "HTTP request duration in seconds, measured until the response finishes.",
  labelNames: ["method", "route", "status_code"],
  buckets: [0.005, 0.01, 0.025, 0.05, 0.1, 0.25, 0.5, 1, 2.5, 5, 10],
  registers: [register],  
});

const requestsInFlight = new client.Gauge({
  name: "http_requests_in_flight",
  help: "Number of HTTP requests currently being handled.",
  registers: [register],
});

const businessOperationsTotal = new client.Counter({
  name: "business_operations_total",
  help: "Outcome counts for important service-specific business operations.",
  labelNames: ["operation", "outcome"],
  registers: [register],   
});

function recordBusinessOperation(operation, outcome) {
  businessOperationsTotal.inc({ operation, outcome });
}

function metricsMiddleware(req, res, next) {
  // Do not count Prometheus scrapes as user/application traffic.
  if (req.path === "/internal/metrics") return next();

  const startedAt = process.hrtime.bigint();
  requestsInFlight.inc();

  res.once("finish", () => {
    requestsInFlight.dec();

    // Use the Express route template, never the raw URL. This prevents
    // IDs, emails, tokens, and other per-request values becoming labels.
    const route = req.route?.path
      ? `${req.baseUrl || ""}${req.route.path}`
      : "unmatched";
    const labels = {
      method: req.method,
      route: String(route),
      status_code: String(res.statusCode),
    };
    const durationSeconds = Number(process.hrtime.bigint() - startedAt) / 1e9;

    requestsTotal.inc(labels);
    requestDuration.observe(labels, durationSeconds);

    if (res.statusCode >= 400) {
      httpErrorsTotal.inc({
        ...labels,
        error_type: res.statusCode >= 500 ? "server" : "client",
      });
    }
  });

  next();
}

async function metricsHandler(_req, res) {
  res.set("Content-Type", register.contentType);
  res.end(await register.metrics());
}

module.exports = { metricsMiddleware, metricsHandler, recordBusinessOperation };
