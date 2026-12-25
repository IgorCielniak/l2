import stdlib.sl
import arr.sl
import str.sl
import encoding.sl
import compress.sl
import hash.sl

# Raw DEFLATE data of the kinds zlib makes (codes longer than the decoder's
# table takes, copies from 1 byte back and from far, fixed codes, stored
# blocks): the length and the CRC-32 of what comes out, and that no start of
# it alone decodes, nor makes the decoder read past it.

word t
    let name:str text:str in
        name write_buf ":" write_buf
        text base64_decode drop let z n in
            z n inflate drop let d:str in
                " " write_buf d nip puti " " write_buf d crc32 putu cr
                d str_free
            end
            0
            n upto let k in
                # (a block of its own size)
                k 1 max halloc dup z k memcpy 2drop
                dup k inflate if str_free swap 1 + swap else 2drop end
                hfree
            end end
            if "a cut text was taken" puts end
            z n str_free
        end
    end
end

word main
    "long codes"
    "BcGDoi3ZFQDA2LYntu1BkuHD1XEb2176/VT9I1eBhqe3qd0P6OVTDdthm7H4UxdcJtWaTYOvIXF9x9e064YOYoA8ePW1G08S1gp8rKaKv3dqy6aqKdnpQ0O9udTQlbAt3A7rfanbbKHiIVZc0RSXFBk+kDfQspwyeOXFbw9bKlJD5tFnLCZQ/BWxlD2KpfrfsI+F8xbOOJGOzrMTQs30cMgvo4jC4LH7k6QCjH6JvSojALY9eXzZzLa6yvcnEyZAjjS9uQYZ4LPL8EO1MdjWwr/2lQ2a0NTkCtH+vCb2e6bqPHtYv84Ur6Z9u8Dhnxeabmpf2zp89KElo+kFbgYKPj7Nf6XKUo6b7QK+C/n9Xgm1Hl6M0S57Oez75+rm+/Xq/meywD7WdyXlO1nXnlYAjtsMt86X4bEXLqJK1a2l8eKOyU0tXrkANqaaNse3iMgtUKkq9Jn+kPHT+SHqoAUim6SUUB2v9Lsr5/8s+2WIoHj8il46igjfkloXkr3BWte+EwFT5W4vgfq7ltZxIh+mCMJlH7ApX4edFmGc9jLKuRDLKLphbHuMGQzgZaH0hpDWE2cpzPVG39ve21sG69oHfk1JXtVZbmMNGC9C/FteiN3RHM83i/KkBGCF9l0z+wGsybi6gDuOufEvXKQ+0Vfjl+xcehf+XdpZvfcXYyd6TBvtx73JQo6ObZWfk2TPQSIWU5dr9xhMYMF2s0sfu+XUShOoCxptICHfCnukgf7uz/L7rtYGEsPsZotJyjXGb2K9lHfCybOZSkx3hV5ebnb/WHWPUbvODx2Ig5pqdI0F7JC/I3ocuhrnjdwW55FU6S4zhnCLoyfOWcemN/n+RmUtLUkIvHSnqj7xg5C/gCNgKu9LOqWsH6tv2cb6lr+VgUWM0C8ZuKDSgj/x/j7Puc/Pibi5mmmymLKwOKpBtoxc6lKEBa/WpIvU1RdfcsBd8tVAoc8r9QrOl8n+2LTEcfEAUfMcpYKlKdX2YZAhIfCT6c/udeYZgHWc7wZ7VNOhSNFX58uxzn/DFAprhGwgCebWWAXZKyeLZSGo63wLl/az39iFwS/pdA0bWh45Dz7oMeZcHZTmHj64qMBJtVMr2LVePskfb5rITcsciPskdj1yyjX052uqKroNc7ucvP1yO/OzUUPt8M3zn3Mj8DjLA+wx9hq/MW8f2WMqUOYnM1DkVU41erO35MT6WbZ8jfVZgh7cvRt1UltTWtNra92z5LS/XTmrrWzJNn6LNdb2DCdcHp+eui1t+Qo2hCW/CF8EniXq0eaV7JkSTc66Hzm25/Bcil18rxDN/nRzG5DDHFaTibYkK0++UGuGysvzC23VnLPFlNbqBOxnLFxM0YuukT1eAlk3r0bTH3fdLSa0tj9ZSD89XKcS5WbV/wE=" t
    "matches near and far"
    "7dcxctRAEEDRq3AAAv3RzEg+DgZDQhUBDjg+ZDyTkELVaoNVR/62tW96z+N49/zt9fXry/f378bTk8PtcDlsh+UwHU6H4ZCDBbcFtwW3BbcFtwW3BbcFtwW3BbcFlwWXBZcFlwWXBZcFlwWXBZcFlwXbgm3BtmBbsC3YFmwLtgXbgm3BsmBZsCxYFiwLlgXLgmXBsmBZMC2YFkwLpgXTgmnBtGBaMC2YFpwWnBacFpwWnBacFpwWnBacFpwWDAuGBcOCYcGwYFgwLBgWDAuGBVmQBVmQBVmQBVmQBVmQBYcFhwWHBYcFhwWHBYcFhwWHBZqYJqaJaWKamCamiWlimpgmpolpYpqYJqaJaWKamCamiWlimpgmpolpYpqYJqaJaWKamCamiWlimpgmpolpYpqYJqaJaWKamCamiWlimpgmpolpYpqYJqaJaWKamCamiWlimpgmpolpYpqYJqaJaWKamCamiWlimpgmpolpYpqYJqaJaWKamCamiWlimpgmpolpYpqYJqaJaWKamCamiWlimpgmpolpYpqYJqaJaWKaKImKKIh6KIdqKIZaKIVKKIQ6KIMqKIIaKIEKKID6J3/qJ37aJ33KJ3y6J3uqJ3qaJ3mKJ3h6J3dqJ3ZaJ3VKJ3Q6J3MqJ3IaJ3EKJ3D6Jm/qJm7aJm3KJmy6JmuqJmqaJmmKJmh6JmdvNrw3X3b8OuBi7orssura6ALnKuVS43rhQe+R6+HnMeSBIM0iKVfCwWeZjxdPPA8hzwX/Kv56/EL8jN+3Px7X4/pPrw/Pj9e/9fr46eXzl8fbH2/Hr715rn3dT4+7v939BA==" t
    "fixed codes"
    "MzYwUEjKLynJSS3WUTCytETmWCBzzJE5ZsgcU2SOCTLHGJljhMwxROYgu8AC2QUWyC6wQHaBBbILLJBdYIHsAgtkF1ggu8AC2QUWyC4wR3aBObILzJFdYI7sAnNkF5gju8Ac2QXmyC4wR3aBObILzJBdYIbsAjNkF5ghu8AM2QVmyC4wQ3aBGbILzJBdYIbsAlNkF5giu8AU2QWmyC4wRXaBKQA=" t
    "stored"
    "ASwB0/47b3F3c3J0V0h1clFedGt3DHJ0clVkYXRwa1dcbGpvdWZycmluXmtxbG52cUlrcW5lZ3J0anNtbHNvXmtmGFt2YHdsY3FzdlZxaHF3a1FqZmRvaHFmYG5pYARecVtqbnJ0anBsZGJ2clVjUXBxZGFpc3F0VW1xdGN0aHBqbmZ1aHZVdWtoc3Jvd1dvc2tma3drZFJkbnB3cWxvdl9rb3RwaGx1bS11dndwZW13aXVxRGxlX3B2b2RsWHRgdWdtamt2and1dGd2dVJVb09td3dmdGxrdFw1d25wc3Z0a2JtXWZwX3NzdHJlbmt0T3JoZGNqcXZRV2hsYHN0dm11YEZjbHdecw9iXiRmZHZzaXJybD1lY3ZodGhscmZganB1dWVNcW52a2VvdXFqa3Y=" t
    "runs"
    "hcGHTQBACADAWZ8O+w8g1RITvYvFw4oeHDS4YbFEC1ZEQAls2kQEzltyoPmBY8sXIsrAwysiMFlSVWdmT9HwUFN9zQsuKEQU4Q0QMQKbNF5mBkdKFPbD3qCEH/tPeIoILdGMmTX5EKHBKRYUM1OlFAcLnwgdVnwQ6bIfuNGfZGCzxMncPZKf12x4FCKCpAkRYTHze8+TDJZBg5lVlRmODk7YoMQnXtY86XciOgLtSMNBRZYnGgAgyRMzlhhmBgDuqph4AICIxHoriiYzi2HnJS7xBQadODjc3ZYeZhGxhYhEephfs9dsxUBEVZXjhZcPHYgIycykvWP+HQ0vEfGGuyNGY/Nih4cvovcetUi43PnEJ/rl0cCjjW0xsxWh5O4ikV6xIiLubpqk4QB3l0REJoOH6XBOiKgLji4z00OJWcTM/CDKT1g+AA==" t
    0
end
