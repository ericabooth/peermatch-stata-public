* test_compat_021.do -- peermatch 0.3.0 (through peerpick) against a frozen
* copy of 0.2.1 (tests/fixtures/peermatch021.ado): the same twins, in the same
* order, at the same distances, on wide, long, strata, caliper, standardized,
* growth, and weighted-path calls.
* Run from the peermatch folder:  do tests/test_compat_021.do
version 16
clear all
set more off
adopath ++ "`c(pwd)'"
adopath ++ "`c(pwd)'/tests/fixtures"
which peermatch
which peermatch021
which peerpick

program define _cmp
    * _cmp "covs" "options": run both versions and compare twins and distances
    args covs opts
    tempname B0 B1 S0 S1
    quietly peermatch021 `covs', `opts' balance stability nodisplay
    local t0 `"`r(twins)'"'
    local d0 "`r(dists)'"
    local k0 = r(k)
    local n0 = r(N_pool)
    local N0 = r(N)
    local kd0 = r(kth_dist)
    local md0 = r(median_dist)
    matrix `B0' = r(balance)
    local ms0 = r(max_stddiff)
    local hs0 = 0
    capture confirm matrix r(stability)
    if !_rc {
        matrix `S0' = r(stability)
        local hs0 = 1
    }
    quietly peermatch `covs', `opts' balance stability nodisplay
    local t1 `"`r(twins)'"'
    local d1 "`r(dists)'"
    matrix `B1' = r(balance)
    assert reldif(r(max_stddiff), `ms0') < 1e-7
    local hs1 = 0
    capture confirm matrix r(stability)
    if !_rc {
        matrix `S1' = r(stability)
        local hs1 = 1
    }
    assert `hs1' == `hs0'
    if `hs0' {
        assert "`: rownames `S1''" == "`: rownames `S0''"
        assert "`: colnames `S1''" == "`: colnames `S0''"
        assert mreldif(`S1', `S0') < 1e-7
    }
    assert r(k) == `k0'
    assert r(N_pool) == `n0'
    assert r(N) == `N0'
    assert reldif(r(kth_dist), `kd0') < 1e-7
    assert reldif(r(median_dist), `md0') < 1e-7
    assert `"`t1'"' == `"`t0'"'
    * the balance table: same rows, same names, same numbers
    assert rowsof(`B1') == rowsof(`B0') & colsof(`B1') == colsof(`B0')
    assert "`: rownames `B1''" == "`: rownames `B0''"
    assert "`: colnames `B1''" == "`: colnames `B0''"
    assert mreldif(`B1', `B0') < 1e-7
    forvalues i = 1/`k0' {
        local a : word `i' of `d0'
        local b : word `i' of `d1'
        assert reldif(`a', `b') < 1e-7
    }
    * the peerpick call that peermatch prints gives the same twins in order
    local pc `"`r(peerpick_cmd)'"'
    tempvar keep
    quietly `pc' replace nodisplay generate(_cx)
    local pk `"`r(peers)'"'
    quietly drop _cx_*
    forvalues i = 1/`k0' {
        local a : word `i' of `t1'
        local b : word `i' of `pk'
        assert `"`a'"' == `"`b'"'
    }
    assert `: word count `pk'' == `k0'
    di as txt `"  match: `covs', `opts' -> `t1'"'
end

sysuse auto, clear
_cmp "mpg price weight" `"id(make) treated("Volvo 260")"'
_cmp "mpg price weight" `"id(make) treated("Volvo 260") ntwins(5) standardize"'
_cmp "mpg price weight" `"id(make) treated("Volvo 260") ntwins(3) strata(foreign)"'
_cmp "mpg price weight" `"id(make) treated("Volvo 260") ntwins(5) caliper(1.5)"'
_cmp "mpg price weight turn" `"id(make) treated("Honda Accord") ntwins(4) strata(foreign)"'
_cmp "mpg price weight turn" `"id(make) treated("Ford Fiesta") ntwins(6)"'
_cmp "mpg price" `"id(make) treated("Buick Regal") ntwins(3) standardize strata(rep78)"'

clear
set seed 4401
set obs 60
gen str4 uid = "s" + string(_n)
gen size = rnormal(10, 2)
gen poor = runiform()
gen rural = mod(_n, 3)
forvalues t = 2015/2020 {
    gen y`t' = 3 + 0.5 * (`t' - 2015) * poor + rnormal(0, 0.4)
}
_cmp "size poor" `"id(uid) treated("s1") pretrend(y2015 y2016 y2017 y2018 y2019 y2020)"'
_cmp "size poor" `"id(uid) treated("s7") pretrend(y2015 y2016 y2017 y2018 y2019 y2020) growth preweight(3) ntwins(5)"'
_cmp "size poor" `"id(uid) treated("s7") pretrend(y2015 y2016 y2017) strata(rural) ntwins(4) standardize"'
_cmp "" `"id(uid) treated("s2") pretrend(y2015 y2016 y2017 y2018) ntwins(3)"'
reshape long y, i(uid) j(year)
_cmp "size poor" `"id(uid) treated("s1") time(year) outcome(y) window(2015 2020)"'
_cmp "size poor" `"id(uid) treated("s9") time(year) outcome(y) window(2016 2019) growth preweight(2) ntwins(5)"'
_cmp "size poor" `"id(uid) treated("s9") time(year) outcome(y) window(2015 2020) strata(rural) ntwins(3)"'
_cmp "" `"id(uid) treated("s3") time(year) outcome(y) window(2015 2020) ntwins(4)"'

di as res "test_compat_021: all checks passed"
