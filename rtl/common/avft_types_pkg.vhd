library ieee;
use ieee.std_logic_1164.all;

package avft_types_pkg is
    subtype system_mode_t is std_logic_vector(3 downto 0);
    subtype result_quality_t is std_logic_vector(1 downto 0);

    constant MODE_INITIALISING      : system_mode_t := "0000";
    constant MODE_TRIPLEX_NOMINAL   : system_mode_t := "0001";
    constant MODE_TRIPLEX_SUSPECT   : system_mode_t := "0010";
    constant MODE_DEGRADED_DUPLEX   : system_mode_t := "0011";
    constant MODE_SPARE_QUALIFYING  : system_mode_t := "0100";
    constant MODE_TRIPLEX_RECOVERED : system_mode_t := "0101";

    constant REPLICA_A_ID : std_logic_vector(1 downto 0) := "00";
    constant REPLICA_B_ID : std_logic_vector(1 downto 0) := "01";
    constant REPLICA_C_ID : std_logic_vector(1 downto 0) := "10";
    constant REPLICA_D_ID : std_logic_vector(1 downto 0) := "11";

    constant INITIAL_ACTIVE_MASK : std_logic_vector(3 downto 0) := "0111";

    constant RESULT_QUALITY_NOMINAL  : result_quality_t := "00";
    constant RESULT_QUALITY_DEGRADED : result_quality_t := "01";
    constant RESULT_QUALITY_INVALID  : result_quality_t := "10";
    constant RESULT_QUALITY_RESERVED : result_quality_t := "11";
end package avft_types_pkg;
