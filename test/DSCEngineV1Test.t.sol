
// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;

import {Test} from "forge-std/Test.sol";

import {DecentralizedStableCoin} from "../src/DecentralizedStableCoin.sol";
import {DSCEngineV1} from "../src/DSCEngineV1.sol";

import {
    ERC1967Proxy
} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";

import {
    AggregatorV3Interface
} from "../src/libraries/OracleLib.sol";


// ==========================================
// MOCK V2 IMPLEMENTATION
// ==========================================

contract DSCEngineV2Mock is DSCEngineV1 {

    function version() external pure returns (uint256) {
        return 2;
    }
}


// ==========================================
// MOCK COLLATERAL TOKEN
// ==========================================

contract MockERC20 is ERC20 {

    uint8 private immutable i_decimals;

    constructor(
        string memory name_,
        string memory symbol_,
        uint8 decimals_
    ) ERC20(name_, symbol_) {
        i_decimals = decimals_;
    }

    function decimals() public view override returns (uint8) {
        return i_decimals;
    }

    function mint(address to, uint256 amount) external {
        _mint(to, amount);
    }
}


// ==========================================
// MOCK CHAINLINK PRICE FEED
// ==========================================

contract MockV3Aggregator is AggregatorV3Interface {

    uint8 private immutable i_decimals;
    int256 private s_answer;
    uint80 private s_roundId;
    uint256 private s_updatedAt;

    constructor(uint8 decimals_, int256 initialAnswer) {
        i_decimals = decimals_;
        s_answer = initialAnswer;
        s_roundId = 1;
        s_updatedAt = block.timestamp;
    }

    function decimals() external view override returns (uint8) {
        return i_decimals;
    }

    function description() external pure override returns (string memory) {
        return "Mock USD Price Feed";
    }

    function version() external pure override returns (uint256) {
        return 1;
    }

    function getRoundData(uint80 roundId)
        external
        view
        override
        returns (uint80, int256, uint256, uint256, uint80)
    {
        return (
            roundId,
            s_answer,
            s_updatedAt,
            s_updatedAt,
            roundId
        );
    }

    function latestRoundData()
        external
        view
        override
        returns (uint80, int256, uint256, uint256, uint80)
    {
        return (
            s_roundId,
            s_answer,
            s_updatedAt,
            s_updatedAt,
            s_roundId
        );
    }

    function updateAnswer(int256 newAnswer) external {
        s_answer = newAnswer;
        s_roundId++;
        s_updatedAt = block.timestamp;
    }

    function setUpdatedAt(uint256 timestamp) external {
        s_updatedAt = timestamp;
    }
}


// ==========================================
// MAIN V1 TEST CONTRACT
// ==========================================

contract DSCEngineV1Test is Test {

    uint256 private constant STARTING_BALANCE = 100 ether;

    uint256 private constant ETH_PRICE = 2000e8;
    uint256 private constant BTC_PRICE = 30000e8;

    address private constant USER = address(1);
    address private constant LIQUIDATOR = address(2);
    address private OWNER;

    DecentralizedStableCoin private dsc;
    DSCEngineV1 private engine;

    ERC1967Proxy private proxy;

    MockERC20 private weth;
    MockERC20 private wbtc;

    MockV3Aggregator private ethUsdPriceFeed;
    MockV3Aggregator private btcUsdPriceFeed;

    function setUp() public {

        OWNER = address(this);

        // Deploy collateral tokens

        weth = new MockERC20("Wrapped Ether", "WETH", 18);
        wbtc = new MockERC20("Wrapped Bitcoin", "WBTC", 8);

        // Deploy price feeds

        ethUsdPriceFeed = new MockV3Aggregator(
            8,
            int256(ETH_PRICE)
        );

        btcUsdPriceFeed = new MockV3Aggregator(
            8,
            int256(BTC_PRICE)
        );

        // Deploy DSC

        dsc = new DecentralizedStableCoin();

        // Prepare tokens

        address[] memory tokens = new address[](2);

        tokens[0] = address(weth);
        tokens[1] = address(wbtc);

        // Prepare feeds

        address[] memory feeds = new address[](2);

        feeds[0] = address(ethUsdPriceFeed);
        feeds[1] = address(btcUsdPriceFeed);

        // Deploy implementation

        DSCEngineV1 implementation = new DSCEngineV1();

        // Encode initialization

        bytes memory initializationData = abi.encodeCall(
            DSCEngineV1.initialize,
            (
                tokens,
                feeds,
                address(dsc)
            )
        );

        // Deploy proxy

        proxy = new ERC1967Proxy(
            address(implementation),
            initializationData
        );

        // Connect engine interface to proxy

        engine = DSCEngineV1(address(proxy));

        // Transfer DSC ownership to proxy

        dsc.transferOwnership(address(proxy));

        // Give tokens to users

        weth.mint(USER, STARTING_BALANCE);
        wbtc.mint(USER, 10 * 1e8);

        weth.mint(LIQUIDATOR, STARTING_BALANCE);

        // Approvals

        vm.prank(USER);
        weth.approve(address(proxy), type(uint256).max);

        vm.prank(USER);
        wbtc.approve(address(proxy), type(uint256).max);

        vm.prank(LIQUIDATOR);
        weth.approve(address(proxy), type(uint256).max);
    }


    // ======================================
    // INITIALIZATION TESTS
    // ======================================

    function testProxyInitializedCorrectly() public view {

        assertEq(engine.getDsc(), address(dsc));

        assertEq(
            engine.getCollateralTokens().length,
            2
        );
    }

    function testDSCOwnerIsProxy() public view {

        assertEq(dsc.owner(), address(proxy));
    }

    function testOwnerIsInitializerCaller() public view {

        assertEq(engine.owner(), OWNER);
    }

    function testCannotInitializeTwice() public {

        address[] memory tokens = new address[](0);
        address[] memory feeds = new address[](0);

        vm.expectRevert();

        engine.initialize(
            tokens,
            feeds,
            address(dsc)
        );
    }


    // ======================================
    // DSC TESTS
    // ======================================

    function testDSCInitialSupplyIsZero() public view {

        assertEq(dsc.totalSupply(), 0);
    }

    function testOnlyEngineCanMintDSC() public {

        vm.expectRevert();

        vm.prank(USER);

        dsc.mint(USER, 100 ether);
    }

    function testOnlyEngineCanBurnDSC() public {

        vm.prank(USER);

        vm.expectRevert();

        dsc.burn(10 ether);
    }


    // ======================================
    // V1 MINTING TESTS
    // ======================================

    function testV1MintingHasZeroFee() public {

        vm.startPrank(USER);

        engine.depositCollateral(
            address(weth),
            1 ether
        );

        engine.mintDsc(500 ether);

        vm.stopPrank();

        assertEq(
            dsc.balanceOf(USER),
            500 ether
        );

        assertEq(
            dsc.balanceOf(address(proxy)),
            0
        );
    }

    function testMintingWithoutCollateralFails() public {

        vm.expectPartialRevert(
            DSCEngineV1.DSCEngine__BreaksHealthFactor.selector
        );

        vm.prank(USER);

        engine.mintDsc(100 ether);
    }


    // ======================================
    // COLLATERAL TESTS
    // ======================================

    function testDepositCollateral() public {

        vm.prank(USER);

        engine.depositCollateral(
            address(weth),
            1 ether
        );

        assertEq(
            engine.getCollateralBalanceOfUser(
                USER,
                address(weth)
            ),
            1 ether
        );

        assertEq(
            weth.balanceOf(address(proxy)),
            1 ether
        );
    }

    function testDepositAndMint() public {

        vm.prank(USER);

        engine.depositCollateralAndMintDsc(
            address(weth),
            1 ether,
            1000 ether
        );

        assertEq(
            dsc.balanceOf(USER),
            1000 ether
        );
    }

    function testCannotDepositZeroCollateral() public {

        vm.expectRevert(
            DSCEngineV1.DSCEngine__NeedsMoreThanZero.selector
        );

        vm.prank(USER);

        engine.depositCollateral(
            address(weth),
            0
        );
    }

    function testCollateralTokensRegistered() public view {

        address[] memory tokens = engine.getCollateralTokens();

        assertEq(tokens.length, 2);
        assertEq(tokens[0], address(weth));
        assertEq(tokens[1], address(wbtc));
    }


    // ======================================
    // PRICE CONVERSION TESTS
    // ======================================

    function testGetUsdValue() public view {

        uint256 value = engine.getUsdValue(
            address(weth),
            1 ether
        );

        assertEq(value, 2000 ether);
    }

    function testGetTokenAmountFromUsd() public view {

        uint256 amount = engine.getTokenAmountFromUsd(
            address(weth),
            100 ether
        );

        assertEq(amount, 0.05 ether);
    }


    // ======================================
    // HEALTH FACTOR TESTS
    // ======================================

    function testHealthFactorWithNoDebtIsMax() public view {

        assertEq(
            engine.getHealthFactor(USER),
            type(uint256).max
        );
    }

    function testHealthFactorAfterMinting() public {

        vm.startPrank(USER);

        engine.depositCollateral(address(weth), 1 ether);

        engine.mintDsc(500 ether);

        vm.stopPrank();

        assertGt(
            engine.getHealthFactor(USER),
            1 ether
        );
    }


    // ======================================
    // BURN TESTS
    // ======================================

    function testBurnDSC() public {

        vm.startPrank(USER);

        engine.depositCollateral(address(weth), 1 ether);

        engine.mintDsc(500 ether);

        dsc.approve(address(proxy), 200 ether);

        engine.burnDsc(200 ether);

        vm.stopPrank();

        (uint256 debt, ) = engine.getAccountInformation(USER);

        assertEq(debt, 300 ether);
        assertEq(dsc.balanceOf(USER), 300 ether);
    }


    // ======================================
    // PRICE DROP TEST
    // ======================================

    function testPriceDropBreaksHealthFactor() public {

        vm.startPrank(USER);

        engine.depositCollateral(address(weth), 1 ether);

        engine.mintDsc(900 ether);

        vm.stopPrank();

        ethUsdPriceFeed.updateAnswer(1000e8);

        assertLt(
            engine.getHealthFactor(USER),
            1 ether
        );
    }


    // ======================================
    // LIQUIDATION TESTS
    // ======================================

    function testLiquidationImprovesHealthFactor() public {

        // User deposits and mints

        vm.startPrank(USER);

        engine.depositCollateral(address(weth), 1 ether);

        engine.mintDsc(900 ether);

        vm.stopPrank();

        // Price drops

        ethUsdPriceFeed.updateAnswer(1000e8);

        // Liquidator deposits and mints

        vm.startPrank(LIQUIDATOR);

        engine.depositCollateral(address(weth), 2 ether);

        engine.mintDsc(500 ether);

        dsc.approve(address(proxy), 500 ether);

        uint256 startingHealthFactor =
            engine.getHealthFactor(USER);

        engine.liquidate(
            address(weth),
            USER,
            400 ether
        );

        uint256 endingHealthFactor =
            engine.getHealthFactor(USER);

        vm.stopPrank();

        assertGt(
            endingHealthFactor,
            startingHealthFactor
        );

        (uint256 remainingDebt, ) =
            engine.getAccountInformation(USER);

        assertEq(remainingDebt, 500 ether);

        assertEq(
            engine.getCollateralBalanceOfUser(
                USER,
                address(weth)
            ),
            0.56 ether
        );

        assertEq(
            weth.balanceOf(LIQUIDATOR),
            STARTING_BALANCE - 2 ether + 0.44 ether
        );

        assertEq(dsc.balanceOf(LIQUIDATOR), 100 ether);

        assertEq(dsc.totalSupply(), 1000 ether);
    }

    function testCannotLiquidateHealthyUser() public {

        vm.startPrank(USER);

        engine.depositCollateral(address(weth), 1 ether);

        engine.mintDsc(500 ether);

        vm.stopPrank();

        vm.startPrank(LIQUIDATOR);

        engine.depositCollateral(address(weth), 2 ether);

        engine.mintDsc(500 ether);

        dsc.approve(address(proxy), 500 ether);

        vm.expectRevert(
            DSCEngineV1.DSCEngine__HealthFactorOk.selector
        );

        engine.liquidate(
            address(weth),
            USER,
            100 ether
        );

        vm.stopPrank();
    }


    // ======================================
    // UUPS AUTHORIZATION TESTS
    // ======================================

    function testUnauthorizedUserCannotUpgrade() public {

        DSCEngineV2Mock newImplementation =
            new DSCEngineV2Mock();

        vm.expectRevert();

        vm.prank(USER);

        engine.upgradeTo(address(newImplementation));
    }

    function testOwnerCanUpgradeImplementation() public {

        DSCEngineV2Mock newImplementation =
            new DSCEngineV2Mock();

        engine.upgradeTo(address(newImplementation));

        DSCEngineV2Mock upgradedEngine =
            DSCEngineV2Mock(address(proxy));

        assertEq(upgradedEngine.version(), 2);
    }


    // ======================================
    // STORAGE PRESERVATION TEST
    // ======================================

    function testStoragePreservedAfterUpgrade() public {

        // Create user position

        vm.startPrank(USER);

        engine.depositCollateral(address(weth), 1 ether);

        engine.mintDsc(500 ether);

        vm.stopPrank();

        uint256 collateralBefore =
            engine.getCollateralBalanceOfUser(
                USER,
                address(weth)
            );

        (uint256 debtBefore, ) =
            engine.getAccountInformation(USER);

        uint256 userBalanceBefore =
            dsc.balanceOf(USER);

        // Upgrade

        DSCEngineV2Mock newImplementation =
            new DSCEngineV2Mock();

        engine.upgradeTo(address(newImplementation));

        DSCEngineV2Mock upgradedEngine =
            DSCEngineV2Mock(address(proxy));

        // Verify V2

        assertEq(upgradedEngine.version(), 2);

        // Verify existing storage

        assertEq(
            upgradedEngine.getCollateralBalanceOfUser(
                USER,
                address(weth)
            ),
            collateralBefore
        );

        (uint256 debtAfter, ) =
            upgradedEngine.getAccountInformation(USER);

        assertEq(debtAfter, debtBefore);

        assertEq(
            dsc.balanceOf(USER),
            userBalanceBefore
        );

        assertEq(dsc.owner(), address(proxy));
    }


    // ======================================
    // ORACLE STALE PRICE TEST
    // ======================================

    function testRevertsWhenPriceFeedIsStale() public {

        vm.warp(10 hours);

        ethUsdPriceFeed.setUpdatedAt(
            block.timestamp - 4 hours
        );

        vm.expectRevert(
            abi.encodeWithSignature(
                "OracleLib__StalePrice()"
            )
        );

        engine.getUsdValue(address(weth), 1 ether);
    }
}
