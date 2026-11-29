/// Interface for robot.
module haedal::robot {
    use sui::tx_context::{TxContext};
    use sui_system::sui_system::{SuiSystemState};

    use haedal::manage::{RobotCap};
    use haedal::staking::{Self, Staking};
  
    public entry fun unstake_inactive_validators_v2(_: &RobotCap, staking: &mut Staking, wrapper: &mut SuiSystemState, ctx: &mut TxContext) {
        staking::assert_version(staking);
        staking::unstake_inactive_validators(staking, wrapper, ctx);
    }

    public entry fun update_validator_rewards_v2(_: &RobotCap, staking: &mut Staking, wrapper: &mut SuiSystemState, validator: address, ctx: &mut TxContext) {
        staking::assert_version(staking);
        staking::update_validator_rewards(staking, wrapper, validator, ctx);
    }

    public entry fun sort_validators_v2(_: &RobotCap, staking: &mut Staking, validators: vector<address>) {
        staking::assert_version(staking);
        staking::sort_validators(staking, validators);
    }

    public entry fun do_stake(
        _: &RobotCap,
        staking: &mut Staking,
        wrapper: &mut SuiSystemState,
        validators: vector<address>,
        ctx: &mut TxContext,
    ) {
        staking::assert_version(staking);
        staking::do_stake(staking, wrapper, validators, ctx);
    }

    public entry fun do_unstake_onchain_v2(
        _: &RobotCap,
        staking: &mut Staking,
        wrapper: &mut SuiSystemState,
        validators: vector<address>,
        ctx: &mut TxContext,
    ) {
        staking::assert_version(staking);
        staking::do_unstake_onchain_by_validator(staking, wrapper, validators, ctx);
    }


}
