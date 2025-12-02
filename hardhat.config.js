require("@nomicfoundation/hardhat-toolbox");
require("dotenv").config();

const { PRIVATE_KEY, SEPOLIA_RPC, POLYGON_RPC } = process.env;

// Accounts task add kiya gaya hai yahan
task("accounts", "Prints the list of accounts", async (taskArgs, hre) => {
  const accounts = await hre.ethers.getSigners();
  for (const account of accounts) {
    console.log(account.address);
  }
});

module.exports = {
  solidity: "0.8.20",

  networks: {
    hardhat: {},
    localhost: {
      url: "http://127.0.0.1:8545",
    },
    ...(SEPOLIA_RPC && {
      sepolia: {
        url: SEPOLIA_RPC,
        accounts: PRIVATE_KEY ? [PRIVATE_KEY] : [],
      },
    }),
    ...(POLYGON_RPC && {
      polygon: {
        url: POLYGON_RPC,
        accounts: PRIVATE_KEY ? [PRIVATE_KEY] : [],
      },
    }),
  }
};
