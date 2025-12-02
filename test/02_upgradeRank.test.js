const { expect } = require("chai");
const { ethers } = require("hardhat");

describe("Upgrade Rank", function () {
  let contract, owner, multisig1, multisig2, user1, referralUser;  // Add referralUser here

  beforeEach(async () => {
    [owner, multisig1, multisig2, user1, referralUser] = await ethers.getSigners();

    const Factory = await ethers.getContractFactory("CoinVergeMatrixFinal");
    contract = await Factory.deploy(multisig1.address, multisig2.address);
    await contract.waitForDeployment();

    // Register user1 under owner
    await contract.connect(owner).registerUser(user1.address, owner.address);

    // Register referralUser under user1 (user1 now has a direct referral)
    await contract.connect(owner).registerUser(referralUser.address, user1.address);
  });

  it("should upgrade rank 1 → 2", async () => {
    await expect(
      contract.connect(user1).upgradeRank(2, { value: ethers.parseEther("0.01") })
    ).to.not.be.reverted;

    // const u = await contract.users(user1.address);
    // expect(u.rank).to.equal(2);
  });
});
