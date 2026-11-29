/// codes reserved for onchain calculate
module haedal::util {

    use sui::object::{ID};
    use sui::table::{Self, Table};
    use sui_system::staking_pool::{Self, PoolTokenExchangeRate};
    use sui_system::sui_system::{Self, SuiSystemState};


    /// these codes are copied and changed from sui_system::staking_pool.move
    public fun calculate_rewards(wrapper: &mut SuiSystemState, pool_id: ID, staked_amount: u64, stake_activation_epoch: u64, current_epoch: u64):u64 {
        if (stake_activation_epoch >= current_epoch) { // no rewards yet, referred sui_system::request_withdraw_stake()
            return 0
        };

        let exchange_rates = sui_system::pool_exchange_rates(wrapper, &pool_id);

        let pool_token_withdraw_amount = {
            let exchange_rate_at_staking_epoch = pool_token_exchange_rate_at_epoch(exchange_rates, stake_activation_epoch);
            get_token_amount(&exchange_rate_at_staking_epoch, staked_amount)
        };

        let new_epoch_exchange_rate = pool_token_exchange_rate_at_epoch(exchange_rates, current_epoch);
        let total_sui_withdraw_amount = get_sui_amount(&new_epoch_exchange_rate, pool_token_withdraw_amount);

        let reward_withdraw_amount =
            if (total_sui_withdraw_amount > staked_amount)
                total_sui_withdraw_amount - staked_amount
            else 0;

        reward_withdraw_amount
    }

    public fun pool_token_exchange_rate_at_epoch(exchange_rates: &Table<u64, PoolTokenExchangeRate>, epoch: u64): PoolTokenExchangeRate {
        // if the pool is inactive at epoch n, there will be no exchange_rates for epoch n+1, n+2, ...
        // just check for the epoches before borrow. And there should be at least 1 exchange_rate existed since the pool is created.
        while (epoch >= 0) {
            if (table::contains(exchange_rates, epoch)) {
                return *table::borrow(exchange_rates, epoch)
            };
            epoch = epoch - 1;
        };

        // should never go here
        return *table::borrow(exchange_rates, epoch)
    }

    public fun pool_token_exchange_rate_at_epoch2(exchange_rates: &Table<u64, PoolTokenExchangeRate>, epoch: u64, activation_epoch: u64): PoolTokenExchangeRate {
        while (epoch >= activation_epoch) {
            if (table::contains(exchange_rates, epoch)) {
                return *table::borrow(exchange_rates, epoch)
            };
            epoch = epoch - 1;
        };
        return pool_token_exchange_rate_at_epoch(exchange_rates, epoch)
    }

    public fun get_sui_amount(exchange_rate: &PoolTokenExchangeRate, token_amount: u64): u64 {
        let sui_amount = staking_pool::sui_amount(exchange_rate);
        let pool_token_amount = staking_pool::pool_token_amount(exchange_rate);

        if (sui_amount == 0 || pool_token_amount == 0) {
            return token_amount
        };
        mul_div(sui_amount, token_amount, pool_token_amount)
    }

    public fun get_token_amount(exchange_rate: &PoolTokenExchangeRate, input_sui_amount: u64): u64 {
        let sui_amount = staking_pool::sui_amount(exchange_rate);
        let pool_token_amount = staking_pool::pool_token_amount(exchange_rate);

        if (sui_amount == 0 || pool_token_amount == 0) {
            return input_sui_amount
        };
        mul_div(pool_token_amount, input_sui_amount, sui_amount)
    }

    public fun mul_div(x: u64, y: u64, z: u64): u64 {
        ((x as u128) * (y as u128) / (z as u128) as u64)
    }

}
