/// Interface for minorsign.
module haedal::minorsign {
    use haedal::manage::{MinorSignCap};
    use haedal::staking::{Self, Staking};
    use haedal::config::{Self};
  
    public entry fun set_withdraw_time_limit_v2(_: &MinorSignCap, staking: &mut Staking, withdraw_time_limit: u64) {
        staking::assert_version(staking);
        config::set_withdraw_time_limit(staking::get_config_mut(staking), withdraw_time_limit);
    }

    public entry fun set_validator_count_v2(_: &MinorSignCap, staking: &mut Staking, validator_count: u64) {
        staking::assert_version(staking);
        config::set_validator_count(staking::get_config_mut(staking), validator_count);
    }

    public entry fun toggle_stake_v2(_: &MinorSignCap, staking: &mut Staking, status: bool) {
        staking::assert_version(staking);
        staking::toggle_stake(staking, status);
    }

}
