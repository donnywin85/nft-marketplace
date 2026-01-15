// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import "@openzeppelin/contracts/security/ReentrancyGuard.sol";
import "@openzeppelin/contracts/security/Pausable.sol";
import "@openzeppelin/contracts/access/Ownable.sol";
import "@openzeppelin/contracts/utils/Counters.sol";

/**
 * @title NFTMarketplace
 * @author Donny Nguyen
 * @notice A decentralized NFT marketplace supporting listings, auctions, and offers
 * @dev Supports ERC721 NFTs with ETH and ERC20 payment options
 */
contract NFTMarketplace is ReentrancyGuard, Pausable, Ownable {
    using SafeERC20 for IERC20;
    using Counters for Counters.Counter;

    // ============ Structs ============

    struct Listing {
        address seller;
        address nftContract;
        uint256 tokenId;
        uint256 price;
        address paymentToken; // address(0) for ETH
        uint256 expiresAt;
        bool isActive;
    }

    struct Auction {
        address seller;
        address nftContract;
        uint256 tokenId;
        uint256 startPrice;
        uint256 reservePrice;
        uint256 highestBid;
        address highestBidder;
        address paymentToken;
        uint256 startTime;
        uint256 endTime;
        bool isActive;
    }

    struct Offer {
        address buyer;
        address nftContract;
        uint256 tokenId;
        uint256 amount;
        address paymentToken;
        uint256 expiresAt;
        bool isActive;
    }

    // ============ State Variables ============

    Counters.Counter private _listingIds;
    Counters.Counter private _auctionIds;
    Counters.Counter private _offerIds;

    mapping(uint256 => Listing) public listings;
    mapping(uint256 => Auction) public auctions;
    mapping(uint256 => Offer) public offers;

    // NFT => TokenId => ListingId
    mapping(address => mapping(uint256 => uint256)) public nftToListingId;
    // NFT => TokenId => AuctionId
    mapping(address => mapping(uint256 => uint256)) public nftToAuctionId;

    // Platform fee in basis points (250 = 2.5%)
    uint256 public platformFee = 250;
    uint256 public constant MAX_PLATFORM_FEE = 1000; // 10%
    uint256 public constant BASIS_POINTS = 10000;

    // Minimum auction duration
    uint256 public minAuctionDuration = 1 hours;
    uint256 public maxAuctionDuration = 30 days;

    // Bid extension time
    uint256 public bidExtensionTime = 15 minutes;

    // Accepted payment tokens
    mapping(address => bool) public acceptedPaymentTokens;

    // Fee recipient
    address public feeRecipient;

    // ============ Events ============

    event ListingCreated(
        uint256 indexed listingId,
        address indexed seller,
        address indexed nftContract,
        uint256 tokenId,
        uint256 price,
        address paymentToken
    );

    event ListingUpdated(uint256 indexed listingId, uint256 newPrice);
    event ListingCancelled(uint256 indexed listingId);
    event ListingSold(
        uint256 indexed listingId,
        address indexed buyer,
        uint256 price,
        uint256 fee
    );

    event AuctionCreated(
        uint256 indexed auctionId,
        address indexed seller,
        address indexed nftContract,
        uint256 tokenId,
        uint256 startPrice,
        uint256 reservePrice,
        uint256 endTime
    );

    event BidPlaced(
        uint256 indexed auctionId,
        address indexed bidder,
        uint256 amount
    );

    event AuctionEnded(
        uint256 indexed auctionId,
        address indexed winner,
        uint256 winningBid
    );

    event AuctionCancelled(uint256 indexed auctionId);

    event OfferCreated(
        uint256 indexed offerId,
        address indexed buyer,
        address indexed nftContract,
        uint256 tokenId,
        uint256 amount
    );

    event OfferAccepted(uint256 indexed offerId, address indexed seller);
    event OfferCancelled(uint256 indexed offerId);
    event OfferExpired(uint256 indexed offerId);

    event PaymentTokenUpdated(address indexed token, bool accepted);
    event PlatformFeeUpdated(uint256 newFee);
    event FeeRecipientUpdated(address newRecipient);

    // ============ Errors ============

    error InvalidPrice();
    error InvalidDuration();
    error NotTokenOwner();
    error NotApproved();
    error ListingNotActive();
    error AuctionNotActive();
    error OfferNotActive();
    error AuctionNotEnded();
    error AuctionEnded();
    error BidTooLow();
    error InvalidPaymentToken();
    error InsufficientPayment();
    error TransferFailed();
    error Unauthorized();
    error ZeroAddress();
    error FeeTooHigh();

    // ============ Constructor ============

    constructor(address _feeRecipient) {
        if (_feeRecipient == address(0)) revert ZeroAddress();
        feeRecipient = _feeRecipient;
        acceptedPaymentTokens[address(0)] = true; // ETH accepted by default
    }

    // ============ Listing Functions ============

    /**
     * @notice Create a fixed-price listing
     * @param nftContract Address of the NFT contract
     * @param tokenId Token ID to list
     * @param price Listing price
     * @param paymentToken Payment token (address(0) for ETH)
     * @param duration Listing duration in seconds
     */
    function createListing(
        address nftContract,
        uint256 tokenId,
        uint256 price,
        address paymentToken,
        uint256 duration
    ) external nonReentrant whenNotPaused returns (uint256) {
        if (price == 0) revert InvalidPrice();
        if (!acceptedPaymentTokens[paymentToken]) revert InvalidPaymentToken();

        IERC721 nft = IERC721(nftContract);
        if (nft.ownerOf(tokenId) != msg.sender) revert NotTokenOwner();
        if (!nft.isApprovedForAll(msg.sender, address(this)) && 
            nft.getApproved(tokenId) != address(this)) {
            revert NotApproved();
        }

        _listingIds.increment();
        uint256 listingId = _listingIds.current();

        listings[listingId] = Listing({
            seller: msg.sender,
            nftContract: nftContract,
            tokenId: tokenId,
            price: price,
            paymentToken: paymentToken,
            expiresAt: block.timestamp + duration,
            isActive: true
        });

        nftToListingId[nftContract][tokenId] = listingId;

        emit ListingCreated(
            listingId,
            msg.sender,
            nftContract,
            tokenId,
            price,
            paymentToken
        );

        return listingId;
    }

    /**
     * @notice Update listing price
     * @param listingId Listing ID to update
     * @param newPrice New price
     */
    function updateListing(uint256 listingId, uint256 newPrice) external {
        Listing storage listing = listings[listingId];
        
        if (!listing.isActive) revert ListingNotActive();
        if (listing.seller != msg.sender) revert Unauthorized();
        if (newPrice == 0) revert InvalidPrice();

        listing.price = newPrice;

        emit ListingUpdated(listingId, newPrice);
    }

    /**
     * @notice Cancel a listing
     * @param listingId Listing ID to cancel
     */
    function cancelListing(uint256 listingId) external {
        Listing storage listing = listings[listingId];
        
        if (!listing.isActive) revert ListingNotActive();
        if (listing.seller != msg.sender) revert Unauthorized();

        listing.isActive = false;
        delete nftToListingId[listing.nftContract][listing.tokenId];

        emit ListingCancelled(listingId);
    }

    /**
     * @notice Buy a listed NFT
     * @param listingId Listing ID to purchase
     */
    function buyListing(uint256 listingId) external payable nonReentrant whenNotPaused {
        Listing storage listing = listings[listingId];
        
        if (!listing.isActive) revert ListingNotActive();
        if (block.timestamp > listing.expiresAt) {
            listing.isActive = false;
            revert ListingNotActive();
        }

        uint256 price = listing.price;
        uint256 fee = (price * platformFee) / BASIS_POINTS;
        uint256 sellerProceeds = price - fee;

        // Handle payment
        if (listing.paymentToken == address(0)) {
            // ETH payment
            if (msg.value < price) revert InsufficientPayment();
            
            // Refund excess
            if (msg.value > price) {
                (bool refunded, ) = payable(msg.sender).call{value: msg.value - price}("");
                if (!refunded) revert TransferFailed();
            }

            // Pay seller
            (bool sentToSeller, ) = payable(listing.seller).call{value: sellerProceeds}("");
            if (!sentToSeller) revert TransferFailed();

            // Pay platform fee
            if (fee > 0) {
                (bool sentFee, ) = payable(feeRecipient).call{value: fee}("");
                if (!sentFee) revert TransferFailed();
            }
        } else {
            // ERC20 payment
            IERC20 paymentToken = IERC20(listing.paymentToken);
            paymentToken.safeTransferFrom(msg.sender, listing.seller, sellerProceeds);
            if (fee > 0) {
                paymentToken.safeTransferFrom(msg.sender, feeRecipient, fee);
            }
        }

        // Transfer NFT
        IERC721(listing.nftContract).safeTransferFrom(
            listing.seller,
            msg.sender,
            listing.tokenId
        );

        listing.isActive = false;
        delete nftToListingId[listing.nftContract][listing.tokenId];

        emit ListingSold(listingId, msg.sender, price, fee);
    }

    // ============ Auction Functions ============

    /**
     * @notice Create an auction
     * @param nftContract Address of the NFT contract
     * @param tokenId Token ID to auction
     * @param startPrice Starting bid price
     * @param reservePrice Reserve price (minimum to sell)
     * @param paymentToken Payment token (address(0) for ETH)
     * @param duration Auction duration in seconds
     */
    function createAuction(
        address nftContract,
        uint256 tokenId,
        uint256 startPrice,
        uint256 reservePrice,
        address paymentToken,
        uint256 duration
    ) external nonReentrant whenNotPaused returns (uint256) {
        if (startPrice == 0) revert InvalidPrice();
        if (duration < minAuctionDuration || duration > maxAuctionDuration) {
            revert InvalidDuration();
        }
        if (!acceptedPaymentTokens[paymentToken]) revert InvalidPaymentToken();

        IERC721 nft = IERC721(nftContract);
        if (nft.ownerOf(tokenId) != msg.sender) revert NotTokenOwner();
        if (!nft.isApprovedForAll(msg.sender, address(this)) && 
            nft.getApproved(tokenId) != address(this)) {
            revert NotApproved();
        }

        // Transfer NFT to marketplace (escrow)
        nft.transferFrom(msg.sender, address(this), tokenId);

        _auctionIds.increment();
        uint256 auctionId = _auctionIds.current();

        auctions[auctionId] = Auction({
            seller: msg.sender,
            nftContract: nftContract,
            tokenId: tokenId,
            startPrice: startPrice,
            reservePrice: reservePrice,
            highestBid: 0,
            highestBidder: address(0),
            paymentToken: paymentToken,
            startTime: block.timestamp,
            endTime: block.timestamp + duration,
            isActive: true
        });

        nftToAuctionId[nftContract][tokenId] = auctionId;

        emit AuctionCreated(
            auctionId,
            msg.sender,
            nftContract,
            tokenId,
            startPrice,
            reservePrice,
            block.timestamp + duration
        );

        return auctionId;
    }

    /**
     * @notice Place a bid on an auction
     * @param auctionId Auction ID
     * @param bidAmount Bid amount (for ERC20, must be approved first)
     */
    function placeBid(uint256 auctionId, uint256 bidAmount) external payable nonReentrant whenNotPaused {
        Auction storage auction = auctions[auctionId];
        
        if (!auction.isActive) revert AuctionNotActive();
        if (block.timestamp >= auction.endTime) revert AuctionEnded();

        uint256 minBid = auction.highestBid > 0 
            ? auction.highestBid + (auction.highestBid * 5 / 100) // 5% increment
            : auction.startPrice;

        if (auction.paymentToken == address(0)) {
            // ETH bid
            if (msg.value < minBid) revert BidTooLow();
            bidAmount = msg.value;

            // Refund previous bidder
            if (auction.highestBidder != address(0)) {
                (bool refunded, ) = payable(auction.highestBidder).call{
                    value: auction.highestBid
                }("");
                if (!refunded) revert TransferFailed();
            }
        } else {
            // ERC20 bid
            if (bidAmount < minBid) revert BidTooLow();
            
            IERC20 paymentToken = IERC20(auction.paymentToken);
            
            // Refund previous bidder
            if (auction.highestBidder != address(0)) {
                paymentToken.safeTransfer(auction.highestBidder, auction.highestBid);
            }

            // Transfer new bid to contract
            paymentToken.safeTransferFrom(msg.sender, address(this), bidAmount);
        }

        auction.highestBid = bidAmount;
        auction.highestBidder = msg.sender;

        // Extend auction if bid placed in last 15 minutes
        if (auction.endTime - block.timestamp < bidExtensionTime) {
            auction.endTime = block.timestamp + bidExtensionTime;
        }

        emit BidPlaced(auctionId, msg.sender, bidAmount);
    }

    /**
     * @notice End an auction and distribute NFT/funds
     * @param auctionId Auction ID to end
     */
    function endAuction(uint256 auctionId) external nonReentrant {
        Auction storage auction = auctions[auctionId];
        
        if (!auction.isActive) revert AuctionNotActive();
        if (block.timestamp < auction.endTime) revert AuctionNotEnded();

        auction.isActive = false;
        delete nftToAuctionId[auction.nftContract][auction.tokenId];

        // Check if reserve met
        if (auction.highestBid >= auction.reservePrice && auction.highestBidder != address(0)) {
            // Auction successful
            uint256 fee = (auction.highestBid * platformFee) / BASIS_POINTS;
            uint256 sellerProceeds = auction.highestBid - fee;

            // Transfer NFT to winner
            IERC721(auction.nftContract).safeTransferFrom(
                address(this),
                auction.highestBidder,
                auction.tokenId
            );

            // Pay seller and fees
            if (auction.paymentToken == address(0)) {
                (bool sentToSeller, ) = payable(auction.seller).call{value: sellerProceeds}("");
                if (!sentToSeller) revert TransferFailed();
                
                if (fee > 0) {
                    (bool sentFee, ) = payable(feeRecipient).call{value: fee}("");
                    if (!sentFee) revert TransferFailed();
                }
            } else {
                IERC20 paymentToken = IERC20(auction.paymentToken);
                paymentToken.safeTransfer(auction.seller, sellerProceeds);
                if (fee > 0) {
                    paymentToken.safeTransfer(feeRecipient, fee);
                }
            }

            emit AuctionEnded(auctionId, auction.highestBidder, auction.highestBid);
        } else {
            // Reserve not met - return NFT to seller
            IERC721(auction.nftContract).safeTransferFrom(
                address(this),
                auction.seller,
                auction.tokenId
            );

            // Refund highest bidder if any
            if (auction.highestBidder != address(0)) {
                if (auction.paymentToken == address(0)) {
                    (bool refunded, ) = payable(auction.highestBidder).call{
                        value: auction.highestBid
                    }("");
                    if (!refunded) revert TransferFailed();
                } else {
                    IERC20(auction.paymentToken).safeTransfer(
                        auction.highestBidder,
                        auction.highestBid
                    );
                }
            }

            emit AuctionEnded(auctionId, address(0), 0);
        }
    }

    /**
     * @notice Cancel auction (only if no bids)
     * @param auctionId Auction ID to cancel
     */
    function cancelAuction(uint256 auctionId) external {
        Auction storage auction = auctions[auctionId];
        
        if (!auction.isActive) revert AuctionNotActive();
        if (auction.seller != msg.sender) revert Unauthorized();
        if (auction.highestBidder != address(0)) revert BidTooLow(); // Has bids

        auction.isActive = false;
        delete nftToAuctionId[auction.nftContract][auction.tokenId];

        // Return NFT to seller
        IERC721(auction.nftContract).safeTransferFrom(
            address(this),
            auction.seller,
            auction.tokenId
        );

        emit AuctionCancelled(auctionId);
    }

    // ============ Offer Functions ============

    /**
     * @notice Make an offer on an NFT
     * @param nftContract NFT contract address
     * @param tokenId Token ID
     * @param amount Offer amount
     * @param paymentToken Payment token
     * @param duration Offer validity duration
     */
    function makeOffer(
        address nftContract,
        uint256 tokenId,
        uint256 amount,
        address paymentToken,
        uint256 duration
    ) external payable nonReentrant whenNotPaused returns (uint256) {
        if (amount == 0) revert InvalidPrice();
        if (!acceptedPaymentTokens[paymentToken]) revert InvalidPaymentToken();

        // Escrow payment
        if (paymentToken == address(0)) {
            if (msg.value < amount) revert InsufficientPayment();
            amount = msg.value;
        } else {
            IERC20(paymentToken).safeTransferFrom(msg.sender, address(this), amount);
        }

        _offerIds.increment();
        uint256 offerId = _offerIds.current();

        offers[offerId] = Offer({
            buyer: msg.sender,
            nftContract: nftContract,
            tokenId: tokenId,
            amount: amount,
            paymentToken: paymentToken,
            expiresAt: block.timestamp + duration,
            isActive: true
        });

        emit OfferCreated(offerId, msg.sender, nftContract, tokenId, amount);

        return offerId;
    }

    /**
     * @notice Accept an offer
     * @param offerId Offer ID to accept
     */
    function acceptOffer(uint256 offerId) external nonReentrant whenNotPaused {
        Offer storage offer = offers[offerId];
        
        if (!offer.isActive) revert OfferNotActive();
        if (block.timestamp > offer.expiresAt) {
            offer.isActive = false;
            revert OfferNotActive();
        }

        IERC721 nft = IERC721(offer.nftContract);
        if (nft.ownerOf(offer.tokenId) != msg.sender) revert NotTokenOwner();

        offer.isActive = false;

        uint256 fee = (offer.amount * platformFee) / BASIS_POINTS;
        uint256 sellerProceeds = offer.amount - fee;

        // Transfer NFT to buyer
        nft.safeTransferFrom(msg.sender, offer.buyer, offer.tokenId);

        // Pay seller
        if (offer.paymentToken == address(0)) {
            (bool sentToSeller, ) = payable(msg.sender).call{value: sellerProceeds}("");
            if (!sentToSeller) revert TransferFailed();
            
            if (fee > 0) {
                (bool sentFee, ) = payable(feeRecipient).call{value: fee}("");
                if (!sentFee) revert TransferFailed();
            }
        } else {
            IERC20 paymentToken = IERC20(offer.paymentToken);
            paymentToken.safeTransfer(msg.sender, sellerProceeds);
            if (fee > 0) {
                paymentToken.safeTransfer(feeRecipient, fee);
            }
        }

        emit OfferAccepted(offerId, msg.sender);
    }

    /**
     * @notice Cancel an offer
     * @param offerId Offer ID to cancel
     */
    function cancelOffer(uint256 offerId) external nonReentrant {
        Offer storage offer = offers[offerId];
        
        if (!offer.isActive) revert OfferNotActive();
        if (offer.buyer != msg.sender) revert Unauthorized();

        offer.isActive = false;

        // Refund buyer
        if (offer.paymentToken == address(0)) {
            (bool refunded, ) = payable(msg.sender).call{value: offer.amount}("");
            if (!refunded) revert TransferFailed();
        } else {
            IERC20(offer.paymentToken).safeTransfer(msg.sender, offer.amount);
        }

        emit OfferCancelled(offerId);
    }

    // ============ Admin Functions ============

    function setPaymentToken(address token, bool accepted) external onlyOwner {
        acceptedPaymentTokens[token] = accepted;
        emit PaymentTokenUpdated(token, accepted);
    }

    function setPlatformFee(uint256 newFee) external onlyOwner {
        if (newFee > MAX_PLATFORM_FEE) revert FeeTooHigh();
        platformFee = newFee;
        emit PlatformFeeUpdated(newFee);
    }

    function setFeeRecipient(address newRecipient) external onlyOwner {
        if (newRecipient == address(0)) revert ZeroAddress();
        feeRecipient = newRecipient;
        emit FeeRecipientUpdated(newRecipient);
    }

    function pause() external onlyOwner {
        _pause();
    }

    function unpause() external onlyOwner {
        _unpause();
    }

    // ============ View Functions ============

    function getListing(uint256 listingId) external view returns (Listing memory) {
        return listings[listingId];
    }

    function getAuction(uint256 auctionId) external view returns (Auction memory) {
        return auctions[auctionId];
    }

    function getOffer(uint256 offerId) external view returns (Offer memory) {
        return offers[offerId];
    }

    function getListingByNFT(address nftContract, uint256 tokenId) 
        external view returns (Listing memory) 
    {
        uint256 listingId = nftToListingId[nftContract][tokenId];
        return listings[listingId];
    }

    function getAuctionByNFT(address nftContract, uint256 tokenId) 
        external view returns (Auction memory) 
    {
        uint256 auctionId = nftToAuctionId[nftContract][tokenId];
        return auctions[auctionId];
    }

    // Required for receiving NFTs
    function onERC721Received(
        address,
        address,
        uint256,
        bytes calldata
    ) external pure returns (bytes4) {
        return this.onERC721Received.selector;
    }

    receive() external payable {}
}
