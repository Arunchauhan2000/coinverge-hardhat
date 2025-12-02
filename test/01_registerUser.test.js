const { expect } = require("chai");
const { ethers } = require("hardhat");

describe("User Registration", function () {
  let contract, owner, multisig1, multisig2, user1;

  beforeEach(async () => {
    [owner, multisig1, multisig2, user1] = await ethers.getSigners();

    const Factory = await ethers.getContractFactory("CoinVergeMatrixFinal");

    contract = await Factory.deploy(multisig1.address, multisig2.address);
    await contract.waitForDeployment();
  });

  it("should register a new user", async () => {
    await contract.connect(owner).registerUser(user1.address, owner.address);

    const u = await contract.users(user1.address);

    expect(u.exists).to.equal(true);
    expect(u.upline).to.equal(owner.address);
  });
});
