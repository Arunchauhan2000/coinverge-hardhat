const { expect } = require("chai");
const { ethers } = require("hardhat");

describe("Withdraw All", function () {
  let contract, owner, m1, m2, user1, referralUser, referralUser2, referralUser3;

  beforeEach(async () => {
    [owner, m1, m2, user1, referralUser, referralUser2, referralUser3] = await ethers.getSigners();
    const Factory = await ethers.getContractFactory("CoinVergeMatrixFinal");
    contract = await Factory.deploy(m1.address, m2.address);
    await contract.waitForDeployment();

    await contract.connect(owner).registerUser(user1.address, owner.address);
    await contract.connect(owner).registerUser(referralUser.address, user1.address);
    await owner.sendTransaction({ to: contract.target, value: ethers.parseEther("1") });
  });

  it("should withdraw earnings + pending payouts", async function () {
    await contract.connect(owner).registerUser(referralUser2.address, user1.address);
    await contract.connect(owner).registerUser(referralUser3.address, user1.address);

    await contract.connect(user1).upgradeRank(2, { value: ethers.parseEther("0.01") });

    await ethers.provider.send("evm_increaseTime", [86400]);
    await ethers.provider.send("evm_mine");
    await contract.connect(user1).claimDailyReTopup();

    const balanceBefore = await ethers.provider.getBalance(user1.address);
    await expect(contract.connect(user1).withdrawAll()).to.not.be.reverted;
    
    const balanceAfter = await ethers.provider.getBalance(user1.address);
    expect(balanceAfter).to.be.gt(balanceBefore);
  });
});
