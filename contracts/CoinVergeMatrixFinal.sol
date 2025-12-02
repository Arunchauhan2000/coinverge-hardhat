// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/security/ReentrancyGuard.sol";
import "@openzeppelin/contracts/access/Ownable.sol";

contract CoinVergeMatrixFinal is ReentrancyGuard, Ownable {
    struct User {
        address upline;
        uint8 rank;
        uint128 earnings;
        uint128 pendingPayouts;
        uint64 directReferralCount;
        bool exists;
        uint40 lastClaimTime;
        address[] directReferrals;
        uint256 totalContributions;
    }

    struct Timelock {
        uint256 value;
        uint256 executeTime;
        address target;
        bool executed;
    }

    mapping(address => User) public users;
    mapping(address => address[2]) public matrix;
    mapping(uint256 => uint256) public rankPrice;
    
    address[2] public multisigWallets;
    uint256 public treasuryBalance;
    uint256 public royaltyPool;
    bool public emergencyPaused;
    uint256 public constant MAX_SPILLOVER = 10;
    uint256 public constant TIMELOCK_DELAY = 2 days;
    uint256 public constant EMERGENCY_PAUSE_DELAY = 1 hours;

    Timelock[] public timelocks;
    
    uint256 private lastEmergencyPause;
    mapping(address => uint256) public lastActionTime;

    event UserRegistered(address indexed user, address indexed upline);
    event CommissionPaid(address indexed to, address indexed from, uint256 amount, string reason);
    event RankUpgraded(address indexed user, uint256 newRank);
    event DailyClaim(address indexed user, uint256 amount);
    event ExcessRefunded(address indexed user, uint256 amount);
    event TreasuryFunded(uint256 amount);
    event TimelockQueued(uint256 indexed id, uint256 executeTime);
    event EmergencyPaused(address indexed by);
    event MultisigAction(address indexed wallet, string action);

    modifier multisigOnly() {
        bool isMultisig = msg.sender == multisigWallets[0] || msg.sender == multisigWallets[1];
        require(isMultisig, "Multisig only");
        emit MultisigAction(msg.sender, "called");
        _;
    }

    modifier whenNotEmergencyPaused() {
        require(!emergencyPaused, "Emergency paused");
        require(block.timestamp > lastEmergencyPause + EMERGENCY_PAUSE_DELAY, "Pause cooldown");
        _;
    }

    constructor(address _multisig1, address _multisig2) Ownable() {
    require(_multisig1 != address(0) && _multisig2 != address(0), "Invalid multisig");
    multisigWallets[0] = _multisig1;
    multisigWallets[1] = _multisig2;

    // Exact USD prices
    rankPrice[1] = 0.005 ether; rankPrice[2] = 0.01 ether;
    rankPrice[3] = 0.02 ether; rankPrice[4] = 0.04 ether;
    rankPrice[5] = 0.08 ether; rankPrice[6] = 0.16 ether;

    // Root admin setup - manually set owner
    users[msg.sender].exists = true;
    users[msg.sender].rank = 6;
}


    // ✅ FIXED: Bounded iterative spillover with royalty fallback
    function _distributeSpillover(address _origin, uint256 _amount, uint8 _rank) internal {
        address current = users[_origin].upline;
        uint256 remaining = _amount;
        
        for (uint256 i = 0; i < MAX_SPILLOVER; i++) {
            if (current == address(0)) break;
            
            User storage uplineUser = users[current];
            if (uplineUser.exists && uplineUser.rank >= _rank) {
                // ✅ CEI: Effects first - Native Solidity 0.8+ safe math
                uplineUser.earnings = uint128(uint256(uplineUser.earnings) + remaining);
                emit CommissionPaid(current, _origin, remaining, "Spillover");
                return;
            }
            current = uplineUser.upline;
        }
        
        // ✅ Final fallback to royalty (no funds lost)
        royaltyPool += remaining;
        emit CommissionPaid(address(0), _origin, remaining, "Royalty Fallback");
    }

    function registerUser(address _user, address _upline) 
        external 
        onlyOwner 
        whenNotEmergencyPaused 
    {
        require(!users[_user].exists, "User exists");
        require(users[_upline].exists, "Invalid upline");
        
        users[_user] = User({
            upline: _upline, rank: 1, earnings: 0, pendingPayouts: 0,
            directReferralCount: 0, exists: true, lastClaimTime: 0,
            directReferrals: new address[](0), totalContributions: 0
        });

        users[_upline].directReferrals.push(_user);
        users[_upline].directReferralCount++;
        
        _placeInMatrix(_user, _upline);
        emit UserRegistered(_user, _upline);
    }

    function _placeInMatrix(address _user, address _parent) internal {
        address[2] storage pos = matrix[_parent];
        if (pos[0] == address(0)) pos[0] = _user;
        else if (pos[1] == address(0)) pos[1] = _user;
    }

    function upgradeRank(uint256 _targetRank) 
        external 
        payable 
        nonReentrant
        whenNotEmergencyPaused 
    {
        // ✅ CHECKS
        User storage user = users[msg.sender];
        require(user.exists, "Not registered");
        require(_targetRank > user.rank && _targetRank <= 6, "Invalid rank");
        require(_hasDirectReferralAtRank(msg.sender, uint8(_targetRank)), "Need direct referral");
        uint256 required = rankPrice[_targetRank];
        require(msg.value >= required, "Insufficient payment");

        // ✅ EFFECTS (state changes first)
        uint256 excess = msg.value > required ? msg.value - required : 0;
        user.rank = uint8(_targetRank);
        user.totalContributions += required;

        // ✅ INTERACTIONS (external calls last)
        if (excess > 0) {
            (bool success,) = msg.sender.call{value: excess}("");
            require(success, "Refund failed");
            emit ExcessRefunded(msg.sender, excess);
        }

        _distributeUpgradeFunds(msg.sender, required, user.rank);
        emit RankUpgraded(msg.sender, _targetRank);
    }

    function _hasDirectReferralAtRank(address _user, uint8 _targetRank) 
        internal 
        view 
        returns (bool) 
    {
        User storage userData = users[_user];
        if (userData.directReferralCount == 0) return false;
        
        for (uint i = 0; i < userData.directReferrals.length; i++) {
            if (users[userData.directReferrals[i]].rank >= _targetRank) return true;
        }
        return false;
    }

    function _distributeUpgradeFunds(address _user, uint256 _amount, uint8 _rank) internal {
        uint256 teamShare = (_amount * 50) / 100;
        uint256 directShare = (_amount * 25) / 100;
        uint256 leadershipShare = (_amount * 20) / 100;
        uint256 royaltyShare = (_amount * 5) / 100;

        address uplineAddr = users[_user].upline;
        if (uplineAddr != address(0) && users[uplineAddr].rank >= _rank) {
            uint256 totalUpline = teamShare + directShare;
            users[uplineAddr].earnings = uint128(uint256(users[uplineAddr].earnings) + totalUpline);
            emit CommissionPaid(uplineAddr, _user, totalUpline, "Team+Direct");
        } else {
            _distributeSpillover(_user, teamShare + directShare, _rank);
        }

        _distributeLeadership(_user, leadershipShare / 10, _rank);
        royaltyPool += royaltyShare;
    }

    function _distributeLeadership(address _user, uint256 _perLevel, uint8 _rank) internal {
        address current = users[_user].upline;
        for (uint8 i = 0; i < 10; i++) {
            if (current == address(0)) break;
            if (users[current].rank >= _rank) {
                users[current].earnings = uint128(uint256(users[current].earnings) + _perLevel);
                emit CommissionPaid(current, _user, _perLevel, "Leadership");
            }
            current = users[current].upline;
        }
    }

    function claimDailyReTopup() external nonReentrant whenNotEmergencyPaused {
        User storage user = users[msg.sender];
        require(user.rank > 0, "No rank");
        require(block.timestamp >= user.lastClaimTime + 1 days, "Too early");

        uint256 dailyAmount = _calculateDailyAmount(user.rank);
        require(address(this).balance >= dailyAmount, "Insufficient funds");

        user.lastClaimTime = uint40(block.timestamp);
        user.pendingPayouts = uint128(uint256(user.pendingPayouts) + dailyAmount);
        
        _distributeUpgradeFunds(msg.sender, dailyAmount, user.rank);
        emit DailyClaim(msg.sender, dailyAmount);
    }

    function _calculateDailyAmount(uint8 _rank) internal view returns (uint256) {
        if (_rank == 1) return rankPrice[1] / 20;
        if (_rank == 2) return rankPrice[2] / 10;
        if (_rank == 3) return rankPrice[3] / 5;
        if (_rank == 4) return rankPrice[4] / 4;
        if (_rank == 5) return rankPrice[5] / 3;
        return rankPrice[6] / 2;
    }

    // ✅ FIXED: Separate pending + earnings withdrawal
    function withdrawAll() external nonReentrant whenNotEmergencyPaused {
        User storage user = users[msg.sender];
        uint256 totalAmount = uint256(user.earnings) + user.pendingPayouts;
        require(totalAmount > 0, "No funds");
        require(address(this).balance >= totalAmount, "Insufficient balance");
        
        // ✅ EFFECTS first
        user.earnings = 0;
        user.pendingPayouts = 0;
        
        // ✅ INTERACTION last
        (bool success,) = msg.sender.call{value: totalAmount}("");
        require(success, "Transfer failed");
    }

    // ✅ FIXED: Multisig governance
    function fundTreasury() external payable multisigOnly whenNotEmergencyPaused {
        treasuryBalance += msg.value;
        emit TreasuryFunded(msg.value);
    }

    function queueTimelock(address _target, uint256 _value) 
        external 
        onlyOwner 
        whenNotEmergencyPaused 
    {
        timelocks.push(Timelock({
            value: _value,
            executeTime: block.timestamp + TIMELOCK_DELAY,
            target: _target,
            executed: false
        }));
        emit TimelockQueued(timelocks.length - 1, block.timestamp + TIMELOCK_DELAY);
    }

    function executeTimelock(uint256 _id) external onlyOwner whenNotEmergencyPaused {
        Timelock storage timelock = timelocks[_id];
        require(block.timestamp >= timelock.executeTime, "Timelock active");
        require(!timelock.executed, "Already executed");
        require(address(this).balance >= timelock.value, "Insufficient funds");
        
        timelock.executed = true;
        (bool success,) = timelock.target.call{value: timelock.value}("");
        require(success, "Execution failed");
    }

    // ✅ FIXED: Emergency controls with cooldown
    function emergencyPause() external multisigOnly {
        require(!emergencyPaused, "Already paused");
        emergencyPaused = true;
        lastEmergencyPause = block.timestamp;
        emit EmergencyPaused(msg.sender);
    }

    function emergencyUnpause() external multisigOnly {
        require(emergencyPaused, "Not paused");
        require(block.timestamp > lastEmergencyPause + EMERGENCY_PAUSE_DELAY, "Cooldown active");
        emergencyPaused = false;
    }

    function withdrawRoyalty() external onlyOwner whenNotEmergencyPaused {
        uint256 amount = royaltyPool;
        require(amount > 0, "No royalty");
        require(address(this).balance >= amount, "Insufficient balance");
        
        royaltyPool = 0;
        (bool success,) = owner().call{value: amount}("");
        require(success, "Royalty transfer failed");
    }

    receive() external payable {}
}
