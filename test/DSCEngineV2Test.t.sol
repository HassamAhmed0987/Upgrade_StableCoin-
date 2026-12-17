// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;

import {Test} from "forge-std/Test.sol";

import {DSCEngineV1} from "../src/DSCEngineV1.sol";
import {DSCEngineV2} from "../src/DSCEngineV2.sol";
import {DecentralizedStableCoin} from "../src/DecentralizedStableCoin.sol";

import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";

import {AggregatorV3Interface} from "../src/libraries/OracleLib.sol";

// ==========================================
// MOCK COLLATERAL
// ==========================================

contract V2MockERC20 is ERC20 {
    constructor() ERC20("Wrapped Ether", "WETH") {}

    function mint(address to, uint256 amount) external {
        _mint(to, amount);
    }
}

// ==========================================
// MOCK PRICE FEED
// ==========================================

contract V2MockPriceFeed is AggregatorV3Interface {
    int256 private s_price;

    constructor(int256 initialPrice) {
        s_price = initialPrice;
    }

    function decimals() external pure override returns (uint8) {
        return 8;
    }

    function description() external pure override returns (string memory) {
        return "ETH / USD";
    }

    function version() external pure override returns (uint256) {
        return 1;
    }

    function getRoundData(
        uint80 roundId
    )
        external
        view
        override
        returns (uint80, int256, uint256, uint256, uint80)
    {
        return (roundId, s_price, block.timestamp, block.timestamp, roundId);
    }

    function latestRoundData()
        external
        view
        override
        returns (uint80, int256, uint256, uint256, uint80)
    {
        return (1, s_price, block.timestamp, block.timestamp, 1);
    }

    function updateAnswer(int256 newPrice) external {
        s_price = newPrice;
    }
}

// ==========================================
// V2 TEST CONTRACT
// ==========================================

contract DSCEngineV2Test is Test {
    address private constant USER = address(1);
    address private constant TREASURY = address(2);
    address private constant NEW_TREASURY = address(3);
    address private constant ATTACKER = address(4);

    uint256 private constant ETH_PRICE = 2000e8;

    DecentralizedStableCoin private dsc;

    DSCEngineV1 private v1;
    DSCEngineV2 private v2;

    ERC1967Proxy private proxy;

    V2MockERC20 private weth;
    V2MockPriceFeed private ethUsdPriceFeed;

    function setUp() public {
        // Deploy collateral and price feed.

        weth = new V2MockERC20();

        ethUsdPriceFeed = new V2MockPriceFeed(int256(ETH_PRICE));

        // Deploy DSC.

        dsc = new DecentralizedStableCoin();

        // Prepare collateral configuration.

        address[] memory tokens = new address[](1);
        tokens[0] = address(weth);

        address[] memory feeds = new address[](1);
        feeds[0] = address(ethUsdPriceFeed);

        // Deploy V1 implementation.

        v1 = new DSCEngineV1();

        // Encode initializer.

        bytes memory initData = abi.encodeCall(
            DSCEngineV1.initialize,
            (tokens, feeds, address(dsc))
        );

        // Deploy ERC1967 proxy.

        proxy = new ERC1967Proxy(address(v1), initData);

        // Connect V1 ABI to proxy.

        DSCEngineV1 engineV1 = DSCEngineV1(address(proxy));

        // Transfer DSC ownership to proxy.

        dsc.transferOwnership(address(proxy));

        // Prepare V2 interface.

        v2 = DSCEngineV2(address(proxy));

        // Give user collateral.

        weth.mint(USER, 10 ether);

        vm.prank(USER);
        weth.approve(address(proxy), type(uint256).max);
    }

    // ======================================
    // HELPER: UPGRADE TO V2
    // ======================================

    function _upgradeToV2() internal {
        DSCEngineV2 implementationV2 = new DSCEngineV2();

        bytes memory initData = abi.encodeCall(
            DSCEngineV2.initializeV2,
            (TREASURY)
        );

        v2.upgradeToAndCall(address(implementationV2), initData);
    }

    // ======================================
    // V1 TESTS
    // ======================================

    function testV1HasZeroMintingFee() public {
        vm.startPrank(USER);

        v2.depositCollateral(address(weth), 1 ether);

        v2.mintDsc(100 ether);

        vm.stopPrank();

        assertEq(dsc.balanceOf(USER), 100 ether);
        assertEq(dsc.totalSupply(), 100 ether);
    }

    // ======================================
    // UPGRADE TESTS
    // ======================================

    function testOwnerCanUpgradeToV2() public {
        _upgradeToV2();

        assertEq(v2.getTreasury(), TREASURY);

        assertEq(v2.getMintingFee(), 1 ether);
    }

    function testUnauthorizedUserCannotUpgrade() public {
        DSCEngineV2 implementationV2 = new DSCEngineV2();

        vm.prank(ATTACKER);

        vm.expectRevert();

        v2.upgradeToAndCall(address(implementationV2), "");
    }

    function testCannotInitializeV2Twice() public {
        _upgradeToV2();

        vm.expectRevert();

        v2.initializeV2(NEW_TREASURY);
    }

    // ======================================
    // STORAGE PRESERVATION
    // ======================================

    function testStoragePreservedAfterV2Upgrade() public {
        vm.startPrank(USER);

        v2.depositCollateral(address(weth), 1 ether);

        v2.mintDsc(100 ether);

        vm.stopPrank();

        uint256 collateralBefore = v2.getCollateralBalanceOfUser(
            USER,
            address(weth)
        );

        (uint256 debtBefore, ) = v2.getAccountInformation(USER);

        _upgradeToV2();

        uint256 collateralAfter = v2.getCollateralBalanceOfUser(
            USER,
            address(weth)
        );

        (uint256 debtAfter, ) = v2.getAccountInformation(USER);

        assertEq(collateralBefore, collateralAfter);
        assertEq(debtBefore, debtAfter);

        assertEq(dsc.balanceOf(USER), 100 ether);
    }

    // ======================================
    // MINTING FEE TESTS
    // ======================================

    function testMint100DSCGives99ToUserAnd1ToTreasury() public {
        _upgradeToV2();

        vm.startPrank(USER);

        v2.depositCollateral(address(weth), 1 ether);

        v2.mintDsc(100 ether);

        vm.stopPrank();

        assertEq(dsc.balanceOf(USER), 99 ether);

        assertEq(dsc.balanceOf(TREASURY), 1 ether);

        assertEq(dsc.totalSupply(), 100 ether);
    }

    function testUserDebtIncludesMintingFee() public {
        _upgradeToV2();

        vm.startPrank(USER);

        v2.depositCollateral(address(weth), 1 ether);

        v2.mintDsc(100 ether);

        vm.stopPrank();

        (uint256 debt, ) = v2.getAccountInformation(USER);

        assertEq(debt, 100 ether);
    }

    function testMintingFeeWorksAfterExistingV1Debt() public {
        // User mints 100 DSC in V1.

        vm.startPrank(USER);

        v2.depositCollateral(address(weth), 1 ether);

        v2.mintDsc(100 ether);

        vm.stopPrank();

        // Upgrade to V2.

        _upgradeToV2();

        // User mints another 100 DSC.

        vm.prank(USER);

        v2.mintDsc(100 ether);

        // Existing 100 + new 99.

        assertEq(dsc.balanceOf(USER), 199 ether);

        assertEq(dsc.balanceOf(TREASURY), 1 ether);

        // Existing debt 100 + new debt 100.

        (uint256 debt, ) = v2.getAccountInformation(USER);

        assertEq(debt, 200 ether);

        assertEq(dsc.totalSupply(), 200 ether);
    }

    function testCannotMintExactlyOneDSC() public {
        _upgradeToV2();

        vm.startPrank(USER);

        v2.depositCollateral(address(weth), 1 ether);

        vm.expectRevert(DSCEngineV2.DSCEngineV2__MintAmountTooSmall.selector);

        v2.mintDsc(1 ether);

        vm.stopPrank();
    }

    function testCannotMintLessThanOneDSC() public {
        _upgradeToV2();

        vm.startPrank(USER);

        v2.depositCollateral(address(weth), 1 ether);

        vm.expectRevert(DSCEngineV2.DSCEngineV2__MintAmountTooSmall.selector);

        v2.mintDsc(0.5 ether);

        vm.stopPrank();
    }

    function testCannotMintWithoutTreasuryInitialization() public {
        DSCEngineV2 implementationV2 = new DSCEngineV2();

        // Upgrade without calling initializeV2.
        v2.upgradeTo(address(implementationV2));

        vm.startPrank(USER);

        v2.depositCollateral(address(weth), 1 ether);

        vm.expectRevert(
            DSCEngineV2.DSCEngineV2__TreasuryNotInitialized.selector
        );

        v2.mintDsc(100 ether);

        vm.stopPrank();
    }

    // ======================================
    // TREASURY TESTS
    // ======================================

    function testOwnerCanUpdateTreasury() public {
        _upgradeToV2();

        v2.setTreasury(NEW_TREASURY);

        assertEq(v2.getTreasury(), NEW_TREASURY);
    }

    function testNonOwnerCannotUpdateTreasury() public {
        _upgradeToV2();

        vm.prank(ATTACKER);

        vm.expectRevert();

        v2.setTreasury(NEW_TREASURY);
    }

    function testCannotSetZeroTreasury() public {
        _upgradeToV2();

        vm.expectRevert(
            DSCEngineV2.DSCEngineV2__InvalidTreasuryAddress.selector
        );

        v2.setTreasury(address(0));
    }

    // ======================================
    // HEALTH FACTOR TEST
    // ======================================

    function testHealthFactorUsesFullMintRequest() public {
        _upgradeToV2();

        vm.startPrank(USER);

        v2.depositCollateral(address(weth), 1 ether);

        v2.mintDsc(100 ether);

        vm.stopPrank();

        uint256 healthFactor = v2.getHealthFactor(USER);

        // Collateral value = $2000
        // Adjusted collateral = $1000
        // Debt = $100

        assertEq(healthFactor, 10 ether);
    }
}
