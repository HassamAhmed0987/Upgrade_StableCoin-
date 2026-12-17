
// SPDX-License-Identifier: MIT
pragma solidity 0.8.19;

import {DSCEngineV1} from "./DSCEngineV1.sol";

contract DSCEngineV2 is DSCEngineV1 {

    // ERRORS

    error DSCEngineV2__InvalidTreasuryAddress();
    error DSCEngineV2__MintAmountTooSmall();
    error DSCEngineV2__TreasuryNotInitialized();

    // CONSTANTS

    uint256 public constant MINTING_FEE = 1e18;

    // STORAGE
    // New V2 storage must always be appended after V1 storage.

    address public s_treasury;

    // EVENTS

    event TreasuryUpdated(
        address indexed oldTreasury,
        address indexed newTreasury
    );

    event MintingFeeCollected(
        address indexed user,
        address indexed treasury,
        uint256 fee
    );

    // V2 INITIALIZER

    function initializeV2(
        address treasuryAddress
    ) external reinitializer(2) onlyOwner {

        if (treasuryAddress == address(0)) {
            revert DSCEngineV2__InvalidTreasuryAddress();
        }

        s_treasury = treasuryAddress;

        emit TreasuryUpdated(address(0), treasuryAddress);
    }

    // UPDATE TREASURY

    function setTreasury(
        address newTreasury
    ) external onlyOwner {

        if (newTreasury == address(0)) {
            revert DSCEngineV2__InvalidTreasuryAddress();
        }

        address oldTreasury = s_treasury;

        s_treasury = newTreasury;

        emit TreasuryUpdated(oldTreasury, newTreasury);
    }

    // OVERRIDE MINT FUNCTION

    function mintDsc(
        uint256 amountDscToMint
    )
        public
        override
        moreThanZero(amountDscToMint)
        nonReentrant
    {
        if (s_treasury == address(0)) {
            revert DSCEngineV2__TreasuryNotInitialized();
        }

        if (amountDscToMint <= MINTING_FEE) {
            revert DSCEngineV2__MintAmountTooSmall();
        }

        // Calculate user amount after fee.

        uint256 userAmount = amountDscToMint - MINTING_FEE;

        // Record full requested amount as user's debt.

        s_DSCMinted[msg.sender] += amountDscToMint;

        // Check health factor using full debt.

        _revertIfHealthFactorIsBroken(msg.sender);

        // Mint DSC to user.

        bool userMinted = i_dsc.mint(
            msg.sender,
            userAmount
        );

        if (!userMinted) {
            revert DSCEngine__MintFailed();
        }

        // Mint fee directly to treasury.

        bool feeMinted = i_dsc.mint(
            s_treasury,
            MINTING_FEE
        );

        if (!feeMinted) {
            revert DSCEngine__MintFailed();
        }

        emit MintingFeeCollected(
            msg.sender,
            s_treasury,
            MINTING_FEE
        );
    }

    // GETTERS

    function getMintingFee() external pure returns (uint256) {
        return MINTING_FEE;
    }

    function getTreasury() external view returns (address) {
        return s_treasury;
    }
}
