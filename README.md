# NFT Marketplace

A fully-featured decentralized NFT marketplace supporting fixed-price listings, English auctions, and offers with multi-token payment support.

## Features

### Trading Mechanisms
- **Fixed-Price Listings**: List NFTs at a set price with expiration
- **English Auctions**: Time-based auctions with reserve prices and bid extensions
- **Offers**: Make offers on any NFT, even if not listed

### Payment Support
- Native ETH payments
- ERC20 token payments (USDC, WETH, etc.)
- Configurable accepted tokens

### Royalty Support
- ERC2981 royalty standard compliance
- Custom royalty registry for collections without ERC2981
- Token-specific and collection-level royalty overrides

### Security
- Reentrancy protection
- Pausable functionality
- Escrow for auctions and offers

## Architecture

```
┌─────────────────────────────────────────────────────────┐
│                    NFTMarketplace                       │
├─────────────────┬─────────────────┬────────────────────┤
│    Listings     │    Auctions     │      Offers        │
│  (Fixed Price)  │   (English)     │   (Open Bids)      │
├─────────────────┴─────────────────┴────────────────────┤
│                   Payment Handler                       │
│              (ETH + ERC20 Support)                     │
├────────────────────────────────────────────────────────┤
│                  RoyaltyRegistry                        │
│           (ERC2981 + Custom Royalties)                 │
└────────────────────────────────────────────────────────┘
```

## Installation

```bash
git clone https://github.com/donnywin85/nft-marketplace.git
cd nft-marketplace

forge install
forge build
forge test
```

## Usage

### Create a Listing
```solidity
// Approve marketplace
IERC721(nftContract).setApprovalForAll(marketplace, true);

// Create listing (7 days, ETH payment)
marketplace.createListing(
    nftContract,
    tokenId,
    1 ether,           // price
    address(0),        // ETH
    7 days             // duration
);
```

### Buy a Listing
```solidity
marketplace.buyListing{value: 1 ether}(listingId);
```

### Create an Auction
```solidity
marketplace.createAuction(
    nftContract,
    tokenId,
    0.1 ether,         // start price
    1 ether,           // reserve price
    address(0),        // ETH
    3 days             // duration
);
```

### Place a Bid
```solidity
marketplace.placeBid{value: 0.5 ether}(auctionId, 0.5 ether);
```

### Make an Offer
```solidity
marketplace.makeOffer{value: 0.5 ether}(
    nftContract,
    tokenId,
    0.5 ether,
    address(0),
    1 days
);
```

## Fee Structure

| Fee Type | Default | Max |
|----------|---------|-----|
| Platform Fee | 2.5% | 10% |
| Royalties | Variable | 10% |

## Testing

```bash
# Run all tests
forge test -vvv

# Run specific test file
forge test --match-path test/NFTMarketplace.t.sol

# Gas report
forge test --gas-report
```

## Deployment

```bash
export PRIVATE_KEY=your_key
export RPC_URL=your_rpc

forge script script/Deploy.s.sol --rpc-url $RPC_URL --broadcast --verify
```

## Security Considerations

1. **Approval Management**: Users must approve the marketplace to transfer NFTs
2. **Auction Escrow**: NFTs are held in escrow during auctions
3. **Bid Extensions**: Auctions extend by 15 minutes if bid placed near end
4. **Payment Security**: All payments use SafeERC20 for token transfers

## License

MIT

## Author

**Donny Nguyen**
- GitHub: [@donnywin85](https://github.com/donnywin85)
- Email: donny.nguyen.business@gmail.com
