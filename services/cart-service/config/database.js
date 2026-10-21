const databaseConfig = {
  username: process.env.DB_USER,
  password: process.env.DB_PASSWORD,
  database: process.env.DB_NAME,
  host: process.env.DB_HOST,
  port: Number(process.env.DB_PORT || 5432),
  dialect: "postgres",
  migrationStorage: "sequelize",
  migrationStorageTableName: "SequelizeMetaCart"
};

module.exports = {
  development: databaseConfig,
  production: databaseConfig,
  test: databaseConfig
};