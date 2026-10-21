module.exports = {
  async up(queryInterface, Sequelize) {
    const tables = await queryInterface.showAllTables();

    const usersTableExists = tables.some((table) => {
      const tableName =
        typeof table === "string" ? table : table.tableName;

      return tableName.toLowerCase() === "users";
    });

    if (usersTableExists) {
      return;
    }

    await queryInterface.createTable("Users", {
      id: {
        type: Sequelize.DataTypes.INTEGER,
        autoIncrement: true,
        primaryKey: true,
        allowNull: false
      },

      name: {
        type: Sequelize.DataTypes.STRING,
        allowNull: false
      },

      email: {
        type: Sequelize.DataTypes.STRING,
        allowNull: false,
        unique: true
      },

      password: {
        type: Sequelize.DataTypes.STRING,
        allowNull: false
      },

      createdAt: {
        type: Sequelize.DataTypes.DATE,
        allowNull: false
      },

      updatedAt: {
        type: Sequelize.DataTypes.DATE,
        allowNull: false
      }
    });
  },

  async down() {
    // Baseline migration.
    // We deliberately do not drop the production Users table.
  }
};