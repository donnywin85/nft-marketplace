// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "@openzeppelin/contracts/access/Ownable.sol";
import "@openzeppelin/contracts/interfaces/IERC2981.sol";

/**
 * @title RoyaltyRegistry
 * @author Donny Nguyen
 * @notice Registry for managing NFT royalty information
 * @dev Supports both ERC2981 and manual royalty configuration
 */
contract RoyaltyRegistry is Ownable {
    // ============ Structs ============

    struct RoyaltyInfo {
        address recipient;
        uint256 percentage; // Basis points (500 = 5%)
        bool isOverride;    // If true, use this instead of ERC2981
    }

    // ============ State Variables ============

    mapping(address => RoyaltyInfo) public collectionRoyalties;
    mapping(address => mapping(uint256 => RoyaltyInfo)) public tokenRoyalties;

    uint256 public constant MAX_ROYALTY = 1000; // 10%

    // ============ Events ============

    event CollectionRoyaltySet(address indexed nftContract, address recipient, uint256 percentage);
    event TokenRoyaltySet(address indexed nftContract, uint256 indexed tokenId, address recipient, uint256 percentage);
    event RoyaltyRemoved(address indexed nftContract, uint256 tokenId);

    // ============ Errors ============

    error RoyaltyTooHigh();
    error ZeroAddress();
    error Unauthorized();

    // ============ External Functions ============

    function setCollectionRoyalty(
        address nftContract,
        address recipient,
        uint256 percentage
    ) external {
        if (percentage > MAX_ROYALTY) revert RoyaltyTooHigh();
        if (recipient == address(0)) revert ZeroAddress();
        
        try Ownable(nftContract).owner() returns (address collectionOwner) {
            if (msg.sender != collectionOwner && msg.sender != owner()) {
                revert Unauthorized();
            }
        } catch {
            if (msg.sender != owner()) revert Unauthorized();
        }

        collectionRoyalties[nftContract] = RoyaltyInfo({
            recipient: recipient,
            percentage: percentage,
            isOverride: true
        });

        emit CollectionRoyaltySet(nftContract, recipient, percentage);
    }

    function setTokenRoyalty(
        address nftContract,
        uint256 tokenId,
        address recipient,
        uint256 percentage
    ) external {
        if (percentage > MAX_ROYALTY) revert RoyaltyTooHigh();
        if (recipient == address(0)) revert ZeroAddress();
        
        try Ownable(nftContract).owner() returns (address collectionOwner) {
            if (msg.sender != collectionOwner && msg.sender != owner()) {
                revert Unauthorized();
            }
        } catch {
            if (msg.sender != owner()) revert Unauthorized();
        }

        tokenRoyalties[nftContract][tokenId] = RoyaltyInfo({
            recipient: recipient,
            percentage: percentage,
            isOverride: true
        });

        emit TokenRoyaltySet(nftContract, tokenId, recipient, percentage);
    }

    function getRoyaltyInfo(
        address nftContract,
        uint256 tokenId,
        uint256 salePrice
    ) external view returns (address recipient, uint256 royaltyAmount) {
        RoyaltyInfo memory tokenRoyalty = tokenRoyalties[nftContract][tokenId];
        if (tokenRoyalty.isOverride) {
            return (tokenRoyalty.recipient, (salePrice * tokenRoyalty.percentage) / 10000);
        }

        RoyaltyInfo memory collectionRoyalty = collectionRoyalties[nftContract];
        if (collectionRoyalty.isOverride) {
            return (collectionRoyalty.recipient, (salePrice * collectionRoyalty.percentage) / 10000);
        }

        try IERC2981(nftContract).royaltyInfo(tokenId, salePrice) returns (
            address erc2981Recipient, uint256 erc2981Amount
        ) {
            return (erc2981Recipient, erc2981Amount);
        } catch {
            return (address(0), 0);
        }
    }
}
