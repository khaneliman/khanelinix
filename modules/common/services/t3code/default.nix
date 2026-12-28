{ lib, ... }:
{
  options.khanelinix.services.t3code.policy.enable =
    lib.mkEnableOption "the managed T3 Code policy and telemetry host block";
}
