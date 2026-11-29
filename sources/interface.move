/// Interface for users.
module haedal::interface {

    use sui::sui::{SUI};
    use sui_system::staking_pool::{StakedSui};
    use sui_system::sui_system::{SuiSystemState};

    use sui::clock::{Clock};
    use sui::coin::{Coin};
    use sui::tx_context::{Self, TxContext};
    use sui::transfer;

    use haedal::hasui::{HASUI};
    use haedal::staking::{Self, Staking, UnstakeTicket};


    public entry fun request_stake(wrapper: &mut SuiSystemState, staking: &mut Staking, input: Coin<SUI>, validator: address, ctx: &mut TxContext) {
        transfer::public_transfer(staking::request_stake_coin(wrapper, staking, input, validator, ctx), tx_context::sender(ctx))
    }

    public entry fun request_unstake_instant(staking: &mut Staking, input: Coin<HASUI>, ctx: &mut TxContext) {
        abort 0
    }

    public entry fun request_unstake_instant_v2(wrapper: &mut SuiSystemState, staking: &mut Staking, input: Coin<HASUI>, ctx: &mut TxContext){
        staking::request_unstake_instant_v2(wrapper, staking, input, ctx);
    }
    
    public entry fun request_unstake_delay(staking: &mut Staking, clock: &Clock, input: Coin<HASUI>, ctx: &mut TxContext) {
        staking::request_unstake_delay(staking, clock, input, ctx);
    }

    public entry fun claim(_staking: &mut Staking, _ticket: UnstakeTicket, _ctx: &mut TxContext) {
        abort 0
    }

    public entry fun claim_v2(wrapper: &mut SuiSystemState, staking: &mut Staking, ticket: UnstakeTicket, ctx: &mut TxContext) {
        staking::claim_v2(wrapper, staking, ticket, ctx);
    }

    public entry fun import_stake_sui_vec(wrapper: &mut SuiSystemState, staking: &mut Staking, inputs: vector<StakedSui>, validator: address, ctx: &mut TxContext) {
        transfer::public_transfer(staking::import_stake_sui_vec(wrapper, staking, inputs, validator, ctx), tx_context::sender(ctx))
    }

    /// Inject rewards.
    public entry fun inject_rewards(_wrapper: &mut SuiSystemState, staking: &mut Staking, input: Coin<SUI>, ctx: &mut TxContext) {
        staking::inject_rewards(_wrapper, staking, input, ctx);
    }
}
