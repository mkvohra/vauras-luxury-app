const express = require("express");
const cors = require("cors");
const jwt = require("jsonwebtoken");
const { sequelize, connectDB } = require("./config/db");
const User = require("./models/User");
const bcrypt = require("bcrypt");
const client = require("prom-client");
const { metricsMiddleware, metricsHandler, recordBusinessOperation } = require("./metrics");


const app = express();

const allowedOrigins = (process.env.CORS_ORIGINS || "")
  .split(",")
  .map((origin) => origin.trim())
  .filter(Boolean);

app.use(
  cors({
    origin: (origin, callback) => {
      // Requests such as curl/server-to-server requests may not have Origin.
      if (!origin) {
        return callback(null, true);
      }

      if (allowedOrigins.includes(origin)) {
        return callback(null, true);
      }

      return callback(new Error("Not allowed by CORS"));
    }
  })
);
app.use(metricsMiddleware);
app.use(express.json());


const collectDefaultMetrics = client.collectDefaultMetrics;

collectDefaultMetrics();


//getting auth-service metrics
// app.get("/api/auth/metrics", async (req, res) => {
//  res.set("Content-Type", client.register.contentType);
//
//  res.end(await client.register.metrics());
// });



// Internal endpoint scraped by Prometheus through the Kubernetes Service.
// It is deliberately outside the public /api/auth ingress path.
app.get("/internal/metrics", metricsHandler);


// connecting to db

//connectDB();


// auto creating table and connecting to db
const startServer = async () => {
  await connectDB();

  app.listen(3000, () => {
    console.log("Server running on port 3000");
  });
};

startServer();





app.get("/api/auth/health", (req, res) => {
  res.status(200).send("OK");
});


app.get("/api/auth/ready", async (req, res) => {
  try {
    await sequelize.authenticate();

    res.status(200).send("READY");
  } catch (error) {
    res.status(503).send("NOT READY");
  }
});





// test route
app.get("/", (req, res) => {
  res.send("Auth Service is running !!");
});







// signup

app.post("/api/auth/signup", async (req, res) => {
  try {
    const { name, email, password } = req.body;

    // check if user already exists
    const existingUser = await User.findOne({
      where: { email }
    });

    if (existingUser) {
      return res.status(400).json({
        message: "User already exists"
      });
    }

    // hash password
    const hashedPassword = await bcrypt.hash(password, 10);

    // create user
    await User.create({
      name,
      email,
      password: hashedPassword
    });

    res.json({
      message: "User created successfully"
    });

  } catch (error) {
    console.error(error);

    res.status(500).json({
      message: "Server error"
    });
  }
});









// login
app.post("/api/auth/login", async (req, res) => {
  try {

    const { email, password } = req.body;

    // find user in DB
    const user = await User.findOne({
      where: { email }
    });

    // user not found
    if (!user) {
      return res.status(400).json({
        message: "User not found"
      });
    }

    // compare password with hash
    const isMatch = await bcrypt.compare(
      password,
      user.password
    );

    // invalid password
    if (!isMatch) {
      return res.status(400).json({
        message: "Invalid password"
      });
    }

    // generate JWT
    const token = jwt.sign(
      { email: user.email },
      process.env.JWT_SECRET,
      { expiresIn: "1h" }
    );

    res.json({ token });

  } catch (error) {

    console.error(error);

    res.status(500).json({
      message: "Server error"
    });
  }
});