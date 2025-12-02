const hre = require("hardhat");

async function main() {
  const [owner, multisig1, multisig2] = await hre.ethers.getSigners();

  const Factory = await hre.ethers.getContractFactory("CoinVergeMatrixFinal");

  const contract = await Factory.deploy(multisig1.address, multisig2.address);

  await contract.waitForDeployment();

  console.log("📌 CoinVergeMatrixFinal deployed at:", await contract.getAddress());
  console.log("Owner:", owner.address);
  console.log("Multisig1:", multisig1.address);
  console.log("Multisig2:", multisig2.address);
}

main().catch((error) => {
  console.error(error);
  process.exitCode = 1;
});
