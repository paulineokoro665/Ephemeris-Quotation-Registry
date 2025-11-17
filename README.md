# Ephemeris Quotation Registry

A decentralized smart contract for managing and tracking market asset quotations with built-in data validation, historical tracking, and multi-contributor support.

## Overview

The Ephemeris Quotation Registry provides a robust system for storing and retrieving price data (quotations) for various market assets. It implements access controls, data freshness checks, and variance validation to ensure data integrity.

## Key Features

### 1. **Multi-Contributor System**
- Registry custodian (admin) can authorize multiple contributors
- Contributors can submit quotation revisions for various tickers
- Built-in authorization checks prevent unauthorized updates

### 2. **Data Validation**
- **Divergence Protection**: Prevents extreme price fluctuations (configurable threshold, default 10%)
- **Freshness Validation**: Marks quotations as obsolete after configurable time period (default 1 hour)
- **Parameter Validation**: Ensures all inputs meet minimum requirements

### 3. **Historical Tracking**
- Complete chronicle of all quotation revisions
- Each revision is timestamped and attributed to its contributor
- Query historical data by ticker and revision ID

### 4. **Configurable Parameters**
- Maximum quotation obsolescence period
- Divergence boundary (variance threshold)
- Authorized contributor management

## Core Functions

### Administrative Functions

**`set-registry-custodian`**
- Transfer custodian role to new principal
- Only callable by current custodian

**`add-contributor` / `remove-contributor`**
- Manage authorized contributors
- Custodian cannot be removed

**`set-maximum-quotation-obsolescence`**
- Configure data freshness requirements
- Value in seconds (must be > 0)

**`set-divergence-boundary`**
- Set maximum allowed price variance
- Value in basis points (100 = 1%, range: 100-5000)

### Data Management

**`revise-quotation`**
```clarity
(revise-quotation ticker valuation granularity)
```
- Submit new quotation for a ticker
- **Parameters**:
  - `ticker`: Asset symbol (1-24 ASCII characters)
  - `valuation`: Price value (must be > 0)
  - `granularity`: Decimal places (0-18)
- Validates contributor authorization, variance, and parameters
- Records revision in chronicle

### Query Functions

**`get-quotation`**
- Retrieve latest quotation for a ticker
- Returns error if data is obsolete or ticker unknown
- **Response**: `{valuation, granularity, latest-revision, latest-chronos, contributor}`

**`get-chronicle-quotation`**
- Fetch historical quotation by revision ID
- **Parameters**: ticker and revision-id

**`is-quotation-obsolete`**
- Check if ticker's quotation exceeds freshness threshold

**`get-quotation-chronicle-count`**
- Get total number of revisions for a ticker

**`is-sanctioned-contributor`**
- Verify if a principal is authorized

**`get-latest-ephemeris-calibration`**
- Get timestamp of most recent quotation update

## Data Structures

### Ticker Quotation
```clarity
{
  valuation: uint,          // Price in USD (8 decimals)
  granularity: uint,        // Decimal precision
  latest-revision: uint,    // Block height
  latest-chronos: uint,     // UNIX timestamp
  contributor: principal    // Data provider
}
```

### Chronicle Record
```clarity
{
  valuation: uint,
  chronos: uint,           // UNIX timestamp
  contributor: principal
}
```

## Error Codes

| Code | Error | Description |
|------|-------|-------------|
| u100 | `ERR-NOT-AUTHORIZED` | Caller lacks permissions |
| u101 | `ERR-INVALID-DATA` | Data retrieval failed |
| u102 | `ERR-UNKNOWN-SYMBOL` | Ticker not found |
| u103 | `ERR-OUTDATED-DATA` | Quotation exceeds freshness threshold |
| u104 | `ERR-DATA-VARIANCE` | Price change exceeds divergence boundary |
| u105 | `ERR-INVALID-PARAMETER` | Invalid function parameters |

## Usage Example

### Initialize Contributors
```clarity
;; As custodian, add a contributor
(contract-call? .ephemeris-quotation-registry add-contributor 'ST1CONTRIBUTOR)
```

### Submit Quotation
```clarity
;; Update BTC price: $45,123.50 (8 decimal places = 4512350000000)
(contract-call? .ephemeris-quotation-registry 
  revise-quotation 
  "BTC" 
  u4512350000000 
  u8)
```

### Query Current Price
```clarity
(contract-call? .ephemeris-quotation-registry get-quotation "BTC")
;; Returns: (ok {valuation: u4512350000000, granularity: u8, ...})
```

### Check Data Freshness
```clarity
(contract-call? .ephemeris-quotation-registry is-quotation-obsolete "BTC")
;; Returns: true/false
```

## Security Considerations

1. **Custodian Key Security**: The custodian has full administrative control
2. **Contributor Trust**: Only authorize trusted data providers
3. **Variance Limits**: Set appropriate divergence boundaries for your use case
4. **Freshness Requirements**: Configure obsolescence period based on asset volatility

## Initialization

On deployment:
- Deployer becomes registry custodian
- Deployer is automatically added as first contributor
- Default parameters are set (1 hour freshness, 10% variance)
