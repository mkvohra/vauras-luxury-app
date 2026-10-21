module.exports = {
  async up(queryInterface, Sequelize) {
    const tables = await queryInterface.showAllTables();

    const cartItemsTableExists = tables.some((table) => {
      const tableName =
        typeof table === "string" ? table : table.tableName;

      return tableName.toLowerCase() === "cartitems";
    });

    if (cartItemsTableExists) {
      return;
    }

    await queryInterface.createTable("CartItems", {
      id: {
        type: Sequelize.DataTypes.INTEGER,
        autoIncrement: true,
        primaryKey: true,
        allowNull: false
      },

      userEmail: {
        type: Sequelize.DataTypes.STRING,
        allowNull: false
      },

      productId: {
        type: Sequelize.DataTypes.INTEGER,
        allowNull: false
      },

      productName: {
        type: Sequelize.DataTypes.STRING,
        allowNull: false
      },

      price: {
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
    // We deliberately do not drop the production CartItems table.
  }
};