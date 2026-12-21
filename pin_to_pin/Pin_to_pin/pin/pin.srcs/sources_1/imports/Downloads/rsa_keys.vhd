-- RSA keys for the chat link. Educational textbook RSA only: do not use for real secrets.
-- 512-bit keys, e = 65537.  Both sites' keys live here so the SAME file goes in both projects.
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

    constant RSA_WIDTH : positive := 512;
    subtype  rsa_word  is unsigned(RSA_WIDTH-1 downto 0);
    constant RSA_E     : rsa_word := to_unsigned(65537, RSA_WIDTH);

    constant RSA_GREEN_N : rsa_word := x"BC4B71130DC7CFDCC562DC31DF4745BBAA0871CD48A7B9A34BC45EB78AE786F6172E7F8F471889844A93BD6C18DF9B651AD3FE250E810041B73BBD254800F74D";
    constant RSA_GREEN_D : rsa_word := x"507CB712FBFB03614D869AB53ECA0A86D381D4937991288B22E207D2D12F72C295E229C06628CA6043E44C6461C511A59F602BECFCD67672746D769EF0F636C9";
    constant RSA_BLUE_N  : rsa_word := x"A8DBD895BC49138233AD68D305B1323FB720CAB6A95D0A9B204940CA52D771429E0A488075736BC2D3537F4B386C521E3D77345BED3630A1C4B1E614858DC1BF";
    constant RSA_BLUE_D  : rsa_word := x"0C844F67BA0F48ACEC1BBC9B77DE8CB5006423E2AA674533FE8EAF88CFDF3C7BEECCAFADD64911A0DB0F89122932EE230CC14CAA25FE178255934D24DD3BDBE1";
end package;
