import { describe, it, expect, beforeEach } from 'vitest';
import { Cl } from '@stacks/transactions';

const accounts = simnet.getAccounts();
const deployer = accounts.get('deployer')!;
const user1 = accounts.get('wallet_1')!;
const user2 = accounts.get('wallet_2')!;

describe('Loyalty Points Aggregator & Exchange', () => {
  
  describe('Program Registration', () => {
    it('should register a new loyalty program', () => {
      const { result } = simnet.callPublicFn(
        'LoyaltyPoints_AggregatorExchange',
        'register-program',
        [Cl.stringAscii('AirlineMiles'), Cl.uint(1000)],
        deployer
      );
      
      expect(result).toBeOk(Cl.uint(1));
    });

    it('should not register program with invalid exchange rate', () => {
      const { result } = simnet.callPublicFn(
        'LoyaltyPoints_AggregatorExchange',
        'register-program',
        [Cl.stringAscii('InvalidProgram'), Cl.uint(0)],
        deployer
      );
      
      expect(result).toBeErr(Cl.uint(107)); // err-invalid-rate
    });

    it('should retrieve registered program details', () => {
      simnet.callPublicFn(
        'LoyaltyPoints_AggregatorExchange',
        'register-program',
        [Cl.stringAscii('HotelPoints'), Cl.uint(500)],
        deployer
      );

      const { result } = simnet.callReadOnlyFn(
        'LoyaltyPoints_AggregatorExchange',
        'get-program',
        [Cl.uint(1)],
        deployer
      );

      expect(result).toBeSome();
    });
  });

  describe('Point Minting', () => {
    beforeEach(() => {
      simnet.callPublicFn(
        'LoyaltyPoints_AggregatorExchange',
        'register-program',
        [Cl.stringAscii('RetailRewards'), Cl.uint(1000)],
        deployer
      );
    });

    it('should mint points to a user', () => {
      const { result } = simnet.callPublicFn(
        'LoyaltyPoints_AggregatorExchange',
        'mint-points',
        [Cl.uint(1), Cl.principal(user1), Cl.uint(5000)],
        deployer
      );
      
      expect(result).toBeOk(Cl.bool(true));
    });

    it('should update user balance after minting', () => {
      simnet.callPublicFn(
        'LoyaltyPoints_AggregatorExchange',
        'mint-points',
        [Cl.uint(1), Cl.principal(user1), Cl.uint(5000)],
        deployer
      );

      const { result } = simnet.callReadOnlyFn(
        'LoyaltyPoints_AggregatorExchange',
        'get-user-balance',
        [Cl.principal(user1), Cl.uint(1)],
        user1
      );

      expect(result).toBeTuple({
        balance: Cl.uint(5000)
      });
    });

    it('should not allow unauthorized minting', () => {
      const { result } = simnet.callPublicFn(
        'LoyaltyPoints_AggregatorExchange',
        'mint-points',
        [Cl.uint(1), Cl.principal(user2), Cl.uint(1000)],
        user1 // unauthorized user
      );
      
      expect(result).toBeErr(Cl.uint(101)); // err-not-authorized
    });
  });

  describe('Point Transfers', () => {
    beforeEach(() => {
      simnet.callPublicFn(
        'LoyaltyPoints_AggregatorExchange',
        'register-program',
        [Cl.stringAscii('CafePoints'), Cl.uint(100)],
        deployer
      );
      
      simnet.callPublicFn(
        'LoyaltyPoints_AggregatorExchange',
        'mint-points',
        [Cl.uint(1), Cl.principal(user1), Cl.uint(10000)],
        deployer
      );
    });

    it('should transfer points between users', () => {
      const { result } = simnet.callPublicFn(
        'LoyaltyPoints_AggregatorExchange',
        'transfer-points',
        [Cl.uint(1), Cl.principal(user2), Cl.uint(3000)],
        user1
      );
      
      expect(result).toBeOk(Cl.bool(true));
    });

    it('should update balances after transfer', () => {
      simnet.callPublicFn(
        'LoyaltyPoints_AggregatorExchange',
        'transfer-points',
        [Cl.uint(1), Cl.principal(user2), Cl.uint(3000)],
        user1
      );

      const sender = simnet.callReadOnlyFn(
        'LoyaltyPoints_AggregatorExchange',
        'get-user-balance',
        [Cl.principal(user1), Cl.uint(1)],
        user1
      );

      const recipient = simnet.callReadOnlyFn(
        'LoyaltyPoints_AggregatorExchange',
        'get-user-balance',
        [Cl.principal(user2), Cl.uint(1)],
        user2
      );

      expect(sender.result).toBeTuple({ balance: Cl.uint(7000) });
      expect(recipient.result).toBeTuple({ balance: Cl.uint(3000) });
    });

    it('should not transfer with insufficient balance', () => {
      const { result } = simnet.callPublicFn(
        'LoyaltyPoints_AggregatorExchange',
        'transfer-points',
        [Cl.uint(1), Cl.principal(user2), Cl.uint(20000)],
        user1
      );
      
      expect(result).toBeErr(Cl.uint(104)); // err-insufficient-balance
    });
  });

  describe('Trade Offers', () => {
    beforeEach(() => {
      // Register two programs
      simnet.callPublicFn(
        'LoyaltyPoints_AggregatorExchange',
        'register-program',
        [Cl.stringAscii('FlightMiles'), Cl.uint(2000)],
        deployer
      );
      
      simnet.callPublicFn(
        'LoyaltyPoints_AggregatorExchange',
        'register-program',
        [Cl.stringAscii('ShopPoints'), Cl.uint(1000)],
        deployer
      );

      // Mint points to users
      simnet.callPublicFn(
        'LoyaltyPoints_AggregatorExchange',
        'mint-points',
        [Cl.uint(1), Cl.principal(user1), Cl.uint(10000)],
        deployer
      );

      simnet.callPublicFn(
        'LoyaltyPoints_AggregatorExchange',
        'mint-points',
        [Cl.uint(2), Cl.principal(user2), Cl.uint(20000)],
        deployer
      );
    });

    it('should create a trade offer', () => {
      const { result } = simnet.callPublicFn(
        'LoyaltyPoints_AggregatorExchange',
        'create-trade-offer',
        [
          Cl.uint(1), // from-program
          Cl.uint(2), // to-program
          Cl.uint(5000), // from-amount
          Cl.uint(10000), // to-amount
          Cl.uint(86400) // duration (1 day in seconds)
        ],
        user1
      );
      
      expect(result).toBeOk(Cl.uint(1)); // trade-id
    });

    it('should accept a trade offer', () => {
      // Create trade offer
      simnet.callPublicFn(
        'LoyaltyPoints_AggregatorExchange',
        'create-trade-offer',
        [Cl.uint(1), Cl.uint(2), Cl.uint(5000), Cl.uint(10000), Cl.uint(86400)],
        user1
      );

      // Accept trade
      const { result } = simnet.callPublicFn(
        'LoyaltyPoints_AggregatorExchange',
        'accept-trade-offer',
        [Cl.uint(1)],
        user2
      );
      
      expect(result).toBeOk(Cl.bool(true));
    });

    it('should cancel a trade offer', () => {
      // Create trade offer
      simnet.callPublicFn(
        'LoyaltyPoints_AggregatorExchange',
        'create-trade-offer',
        [Cl.uint(1), Cl.uint(2), Cl.uint(5000), Cl.uint(10000), Cl.uint(86400)],
        user1
      );

      // Cancel trade
      const { result } = simnet.callPublicFn(
        'LoyaltyPoints_AggregatorExchange',
        'cancel-trade-offer',
        [Cl.uint(1)],
        user1
      );
      
      expect(result).toBeOk(Cl.bool(true));
    });

    it('should not accept own trade offer', () => {
      simnet.callPublicFn(
        'LoyaltyPoints_AggregatorExchange',
        'create-trade-offer',
        [Cl.uint(1), Cl.uint(2), Cl.uint(5000), Cl.uint(10000), Cl.uint(86400)],
        user1
      );

      const { result } = simnet.callPublicFn(
        'LoyaltyPoints_AggregatorExchange',
        'accept-trade-offer',
        [Cl.uint(1)],
        user1 // same user
      );
      
      expect(result).toBeErr(Cl.uint(111)); // err-self-trade
    });
  });

  describe('User Statistics', () => {
    beforeEach(() => {
      simnet.callPublicFn(
        'LoyaltyPoints_AggregatorExchange',
        'register-program',
        [Cl.stringAscii('GymPoints'), Cl.uint(500)],
        deployer
      );
      
      simnet.callPublicFn(
        'LoyaltyPoints_AggregatorExchange',
        'register-program',
        [Cl.stringAscii('FoodPoints'), Cl.uint(750)],
        deployer
      );

      simnet.callPublicFn(
        'LoyaltyPoints_AggregatorExchange',
        'mint-points',
        [Cl.uint(1), Cl.principal(user1), Cl.uint(10000)],
        deployer
      );

      simnet.callPublicFn(
        'LoyaltyPoints_AggregatorExchange',
        'mint-points',
        [Cl.uint(2), Cl.principal(user2), Cl.uint(15000)],
        deployer
      );
    });

    it('should update user stats after trade', () => {
      // Create and accept trade
      simnet.callPublicFn(
        'LoyaltyPoints_AggregatorExchange',
        'create-trade-offer',
        [Cl.uint(1), Cl.uint(2), Cl.uint(5000), Cl.uint(7500), Cl.uint(86400)],
        user1
      );

      simnet.callPublicFn(
        'LoyaltyPoints_AggregatorExchange',
        'accept-trade-offer',
        [Cl.uint(1)],
        user2
      );

      const stats1 = simnet.callReadOnlyFn(
        'LoyaltyPoints_AggregatorExchange',
        'get-user-stats',
        [Cl.principal(user1)],
        user1
      );

      const stats2 = simnet.callReadOnlyFn(
        'LoyaltyPoints_AggregatorExchange',
        'get-user-stats',
        [Cl.principal(user2)],
        user2
      );

      expect(stats1.result).toBeTuple({
        'total-trades': Cl.uint(1),
        'total-volume': Cl.uint(5000),
        'reputation-score': Cl.uint(101)
      });

      expect(stats2.result).toBeTuple({
        'total-trades': Cl.uint(1),
        'total-volume': Cl.uint(7500),
        'reputation-score': Cl.uint(101)
      });
    });
  });
});