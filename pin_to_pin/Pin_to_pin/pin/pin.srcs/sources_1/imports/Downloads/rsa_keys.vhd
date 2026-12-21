-- RSA keys for the chat link. Educational textbook RSA only: do not use for real secrets.
-- 256-bit keys, e = 65537.  Both sites' keys live here so the SAME file goes in both projects.
--
-- ONLY EDIT: const_site_green below.
--   Green board's build: true      Blue board's build: false
-- Each board encrypts with the other site's public key and decrypts with its own private key.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

package rsa_keys is
    ---------------- SITE SWITCH ----------------
    constant const_site_green : boolean := false;
    ---------------------------------------------

    constant RSA_WIDTH : positive := 256;
    subtype  rsa_word  is unsigned(RSA_WIDTH-1 downto 0);
    constant RSA_E     : rsa_word := to_unsigned(65537, RSA_WIDTH);

    constant RSA_GREEN_N : rsa_word := x"B681D28D7149DF45D3048E441240024230E9DA84ADAFC5112CBF01E6DCF6E7E9";
    constant RSA_GREEN_D : rsa_word := x"332F3DA9C577FE524AD8203E1F102C9181D14DEDB68E46EC36FFE38CAA0BBAC1";
    constant RSA_BLUE_N  : rsa_word := x"98F1E4C9C6C2FAC1F80CF90DD89979DF2F45B92A79152BEDBDD18ED88CA16963";
    constant RSA_BLUE_D  : rsa_word := x"8C3E126A2B0592E5D5CC1F7B60C7AA855F5DE7842D282D0F7E60E91544E94B21";
end package;
