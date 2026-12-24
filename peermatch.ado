*! version 0.3.1  2026-12-24  Eric A. Booth, Sr Researcher, Texas 2036
*! peermatch: policy-twin selection by Mahalanobis distance (runs through peerpick)
* 0.3.1  2026-12-24  works with peerpick 0.3.0
* 0.3.0  2026-12-20  peermatch runs through peerpick 0.2.0 (method knn, or method
*                   trajectory for time()/outcome()/window()), so the twins also
*                   get peerpick's pruning report, checks, status variable, and
*                   stored counts.  Syntax, defaults, and the r() names of 0.2.1
*                   are kept.  generate() is missing for units outside the
*                   treated unit's strata().
* 0.2.1  2026-11-14  new command name
* 0.2.0  2026-11-14  strata(), caliper(), pretrend(), time()/outcome()/window(),
*                   balance, support line, stability, saving()
* 0.1.1  2026-11-09  maintenance release
* 0.1.0  2026-07-06  first release

program define peermatch, rclass
    version 16.0
    syntax [varlist(default=none numeric)] [if] [in], ///
        ID(varname) Treated(string) ///
        [ Ntwins(integer 3) GENerate(name) STANDardize ///
          STRata(varlist) CALiper(real -1) ///
          PREtrend(varlist numeric) GROWth PREWeight(real 1) ///
          TIme(varname numeric) OUTcome(varname numeric) WINdow(numlist min=2 max=2 sort) ///
          BALance STABility SAVing(string asis) noDISPlay ]

    capture which peerpick
    if _rc {
        display as error "peermatch 0.3 runs through peerpick 0.2.0 or newer; install it with"
        display as error `"  net install peerpick, from("https://raw.githubusercontent.com/ericabooth/peerpick-stata-public/main/") replace"'
        exit 199
    }
    local covs `varlist'
    if "`covs'" == "" & "`pretrend'" == "" & "`time'" == "" {
        display as error "give at least one covariate, or pretrend(), or time() with outcome() and window()"
        exit 198
    }
    if `preweight' <= 0 {
        display as error "preweight() must be positive"
        exit 198
    }
    if `caliper' == 0 | (`caliper' < 0 & `caliper' != -1) {
        display as error "caliper() must be positive"
        exit 198
    }
    if `ntwins' < 1 {
        display as error "ntwins() must be a positive integer"
        exit 198
    }
    local panel = ("`time'" != "" | "`outcome'" != "" | "`window'" != "")
    if `panel' {
        if "`time'" == "" | "`outcome'" == "" | "`window'" == "" {
            display as error "time(), outcome(), and window(first last) go together"
            exit 198
        }
        if "`pretrend'" != "" {
            display as error "pretrend() is for wide data; with time() give outcome() and window() instead"
            exit 198
        }
    }
    if "`generate'" != "" confirm new variable `generate'

    * ---- the checks of 0.2.1, so error codes stay the same -------------------
    marksample touse, novarlist
    markout `touse' `covs' `pretrend'
    markout `touse' `id' `strata', strok
    if `panel' {
        tokenize `window'
        local w0 `1'
        local w1 `2'
    }
    tempvar id_str
    capture confirm string variable `id'
    if _rc == 0 quietly gen `id_str' = strtrim(`id')
    else quietly gen `id_str' = strtrim(string(`id', "%16.0g"))
    quietly replace `touse' = 0 if `id_str' == ""
    local treatval = strtrim(`"`treated'"')
    if `"`treatval'"' == "" {
        display as error "treated() cannot be empty"
        exit 198
    }
    tempvar onerow
    if `panel' quietly bysort `touse' `id' (`time'): gen byte `onerow' = (_n == 1) & `touse'
    else quietly gen byte `onerow' = `touse'
    quietly count if `id_str' == `"`treatval'"' & `onerow'
    if r(N) == 0 {
        display as error `"treated unit "`treatval'" not found in `id' (within the estimation sample)"'
        exit 111
    }
    if r(N) > 1 {
        display as error `"treated unit "`treatval'" matches `r(N)' observations in `id'; ids must be unique"'
        exit 459
    }
    tempvar cand
    quietly gen byte `cand' = `onerow' & `id_str' != `"`treatval'"'
    foreach s of local strata {
        capture confirm string variable `s'
        if _rc == 0 {
            quietly levelsof `s' if `id_str' == `"`treatval'"' & `touse', local(sv) clean
            quietly replace `cand' = 0 if `s' != `"`sv'"'
        }
        else {
            quietly summarize `s' if `id_str' == `"`treatval'"' & `touse', meanonly
            quietly replace `cand' = 0 if `s' != r(min)
        }
    }
    quietly count if `cand'
    local npool0 = r(N)
    if `npool0' < 1 {
        display as error "no comparison units: the sample holds only the treated unit" _c
        if "`strata'" != "" display as error ", or no other unit shares its strata() values"
        else display as error ""
        exit 2001
    }
    if `ntwins' > `npool0' {
        if "`strata'" != "" display as error "ntwins(`ntwins') exceeds the `npool0' comparison unit(s) that share the treated unit's strata() values"
        else display as error "ntwins(`ntwins') exceeds the `npool0' available comparison units"
        exit 198
    }
    if "`covs'" != "" & "`pretrend'" == "" & !`panel' {
        * every covariate constant: distances are undefined
        local nonconst 0
        foreach v of local covs {
            quietly summarize `v' if `touse'
            if r(sd) > 0 & r(sd) < . local nonconst 1
        }
        if !`nonconst' {
            if "`standardize'" != "" {
                display as error "all covariates are constant; distances are undefined"
                exit 198
            }
            display as error "covariance matrix has rank 0; distances are undefined"
            exit 506
        }
    }

    * ---- run peerpick --------------------------------------------------------
    local metric = cond("`standardize'" != "", "standardized", "mahalanobis")
    local dist   = cond("`standardize'" != "", "euclidean", "mahalanobis")
    local opts `"id(`id') focal(`"`treatval'"') k(`ntwins') distance(`dist') nodisplay replace"'
    if "`strata'" != "" local opts `"`opts' strata(`strata')"'
    if `caliper' > 0    local opts `"`opts' caliper(`caliper')"'
    if `panel' {
        local opts `"`opts' method(trajectory) time(`time') outcome(`outcome') pre(`w0' `w1') pathweight(`preweight') `growth'"'
    }
    else if "`pretrend'" != "" {
        local opts `"`opts' method(knn) path(`pretrend') pathweight(`preweight') `growth'"'
    }
    tempvar g
    local gp = substr("`g'", 1, 20)
    local oldlast `"$PEERPICK_last"'
    local oldsv   `"$PEERPICK_sigvars"'
    local oldsig  `"$PEERPICK_sig"'
    capture noisily peerpick `covs' `if' `in', `opts' generate(`gp')
    local rc = _rc
    if `rc' {
        global PEERPICK_last `"`oldlast'"'
        global PEERPICK_sigvars `"`oldsv'"'
        global PEERPICK_sig `"`oldsig'"'
        capture drop `gp'_*
        exit `rc'
    }
    local k        = r(k)
    local N        = r(N)
    local npool    = r(N_pool)
    local kth      = r(kth_dist)
    local med      = r(median_dist)
    local maxsmd   = r(max_stddiff)
    local ptext    `"`r(prune_text)'"'
    local checks   `"`r(checks)'"'
    local ctext    `"`r(checks_text)'"'
    local ctext0   `"`ctext'"'
    local note     `"`r(note)'"'
    tempname B ST PR
    capture confirm matrix r(balance)
    local haveB = (_rc == 0)
    if `haveB' {
        matrix `B' = r(balance)
        matrix `B' = `B'[1..., 1..4]
    }
    matrix `ST' = r(status)
    matrix `PR' = r(prune)
    if `haveB' matrix colnames `B' = treated twins sample stddiff
    if `k' < `ntwins' & `caliper' > 0 & "`display'" == "" {
        display as text "note: caliper(`caliper') leaves `k' of the `ntwins' twins requested"
    }

    * twins and distances in rank order
    tempvar first
    if `panel' {
        * the first row of each unit within the estimation sample
        quietly bysort `id' (`time'): gen long `first' = sum(`gp'_status < .)
        quietly replace `first' = (`first' == 1 & `gp'_status < .)
    }
    else quietly gen byte `first' = 1
    local twins ""
    local dists ""
    forvalues r = 1/`k' {
        quietly levelsof `id_str' if `gp'_rank == `r' & `first', local(u) clean
        quietly summarize `gp'_dist if `gp'_rank == `r' & `first', meanonly
        local twins `"`twins' `"`u'"'"'
        local dd = strofreal(r(mean), "%12.0g")
        local dists `dists' `dd'
    }
    local twins : list retokenize twins
    local dists = strtrim("`dists'")

    * ---- stability: drop one ingredient and re-pick ------------------------------
    tempname S
    local ns 0
    if "`stability'" != "" {
        quietly peerpick stability, nodisplay
        capture confirm matrix r(dropfactor)
        if !_rc {
            matrix `S' = r(dropfactor)
            local rn : rownames `S'
            local snames ""
            tempname S2
            local i 0
            foreach v of local rn {
                local ++i
                local ncov : word count `covs'
                * 0.2.1 dropped single covariates only when there were two or more
                if !inlist("`v'", "covariates_only", "path_only") & `ncov' < 2 continue
                local lab = cond("`v'" == "covariates_only", "covariates only", cond("`v'" == "path_only", "pre-trend only", "-`v'"))
                matrix `S2' = nullmat(`S2') \ (`S'[`i', 2], `S'[`i', 4], `S'[`i', 3])
                local snames `"`snames' "`lab'""'
                local ++ns
            }
            if `ns' > 0 {
                matrix `S' = `S2'
                matrix colnames `S' = twins shared overlap
            }
        }
    }
    global PEERPICK_last `"`oldlast'"'
    global PEERPICK_sigvars `"`oldsv'"'
    global PEERPICK_sig `"`oldsig'"'

    * ---- display ---------------------------------------------------------------
    * the same call in peerpick, which is where new work should go
    local pp `"peerpick `covs'"'
    if `"`if'`in'"' != "" local pp `"`pp' `if' `in'"'
    local pp `"`pp', id(`id') focal(`"`treatval'"') k(`ntwins')"'
    if "`standardize'" != "" local pp `"`pp' distance(euclidean)"'
    if "`strata'" != ""      local pp `"`pp' strata(`strata')"'
    if `caliper' > 0         local pp `"`pp' caliper(`caliper')"'
    if `panel'               local pp `"`pp' method(trajectory) time(`time') outcome(`outcome') pre(`w0' `w1')"'
    else if "`pretrend'" != "" local pp `"`pp' path(`pretrend')"'
    if ("`pretrend'" != "" | `panel') & `preweight' != 1 local pp `"`pp' pathweight(`preweight')"'
    if "`growth'" != ""      local pp `"`pp' growth"'
    if "`display'" == "" {
        display as text ""
        display as text "note: peermatch now runs through peerpick; new work should use peerpick directly."
        display as text "  the same twins: " as result `"`pp'"'
        if "`stability'" != "" display as text "  then:           " as result "peerpick stability"
        if `"`saving'"' != "" display as text "  peerpick's ledger() writes every unit with its status and reason"
        display as text ""
        display as text "Policy twins for " as result `"`treatval'"' as text " (metric: " ///
            cond("`standardize'" != "", "Euclidean on z-scores", "Mahalanobis") ///
            cond("`pretrend'" != "" | `panel', " + pre-trend path", "") ", `npool' comparison units)"
        display as text "{hline 48}"
        display as text %-6s "Rank" " " %-28s "Unit" " " %12s "Distance"
        display as text "{hline 48}"
        forvalues r = 1/`k' {
            local u : word `r' of `twins'
            local d : word `r' of `dists'
            display as text %-6.0f `r' " " as result %-28s `"`u'"' " " %12.4f `d'
        }
        display as text "{hline 48}"
        display as text "support: twin `k' is at distance " as result %6.3f `kth' ///
            as text "; the median candidate is at " as result %6.3f `med' _c
        if `kth' > `med' display as text " (the shortlist reaches past the typical candidate)"
        else display
        display as text "units: `ptext'"
        while `"`ctext'"' != "" {
            local p = strpos(`"`ctext'"', " || ")
            if `p' == 0 {
                local one `"`ctext'"'
                local ctext ""
            }
            else {
                local one = substr(`"`ctext'"', 1, `p' - 1)
                local ctext = substr(`"`ctext'"', `p' + 4, .)
            }
            display as text "check: " as result `"`one'"'
        }
        if "`balance'" != "" & `haveB' {
            local nb = rowsof(`B')
            local bn : rownames `B'
            display as text ""
            display as text "Balance: standardized difference = (twin mean - treated) / sample SD"
            display as text "{hline 64}"
            display as text %-20s "covariate" %11s "treated" %11s "twins" %11s "sample" %10s "std diff"
            display as text "{hline 64}"
            forvalues i = 1/`nb' {
                local v : word `i' of `bn'
                display as text %-20s abbrev("`v'", 20) as result %11.3g `B'[`i', 1] %11.3g `B'[`i', 2] %11.3g `B'[`i', 3] %10.2f `B'[`i', 4]
            }
            display as text "{hline 64}"
            display as text "largest |std diff| = " as result %5.2f `maxsmd' _c
            if `maxsmd' > 0.25 display as text "  (above 0.25: the twins do not match on every covariate)"
            else display
        }
        if "`stability'" != "" {
            if `ns' > 0 {
                display as text ""
                display as text "Stability: re-pick with one ingredient removed (overlap = Jaccard index with the base shortlist)"
                display as text "{hline 56}"
                display as text %-24s "removed" %8s "twins" %8s "shared" %10s "overlap"
                display as text "{hline 56}"
                forvalues i = 1/`ns' {
                    local t : word `i' of `snames'
                    display as text %-24s "`t'" as result %8.0f `S'[`i', 1] %8.0f `S'[`i', 2] %10.2f `S'[`i', 3]
                }
                display as text "{hline 56}"
            }
            else display as text "stability: needs at least two covariates, or covariates plus pretrend()"
        }
    }

    * ---- generate(): distance for every candidate, 0 for the treated unit ------
    if "`generate'" != "" {
        quietly gen double `generate' = `gp'_dist
        quietly replace `generate' = 0 if `gp'_status == 1
        if `panel' {
            tempvar gm
            quietly bysort `id': egen double `gm' = max(`generate')
            quietly replace `generate' = `gm' if `gp'_status < .
        }
        if "`standardize'" != "" label variable `generate' "Euclidean distance (z-scored covariates) to `treatval'"
        else label variable `generate' "Mahalanobis distance to `treatval'"
        if "`pretrend'" != "" | `panel' label variable `generate' "Distance (covariates and pre-trend) to `treatval'"
        if "`display'" == "" display as text `"distance to "`treatval'" stored in {bf:`generate'}"'
    }

    * ---- ledger file: the shortlist with what produced it ------------------------
    if `"`saving'"' != "" {
        * one row per unit; in the panel form, the last period of the window,
        * whose covariates and strata the match used
        tempvar twinrank ledrow
        if `panel' quietly gen byte `ledrow' = (`time' == `w1' & `gp'_status < .)
        else quietly gen byte `ledrow' = 1
        quietly gen int `twinrank' = `gp'_rank if `ledrow'
        quietly replace `twinrank' = 0 if `gp'_status == 1 & `ledrow'
        _tm_save `covs' `pretrend', saving(`saving') id(`id') rank(`twinrank') ///
            treated(`treatval') metric(`metric') strata(`strata') caliper(`caliper') ///
            showtab(`=("`display'" == "")')
    }
    capture drop `gp'_*

    * ---- stored results (the names of 0.2.1, plus peerpick's report) ----------
    return scalar N        = `N'
    return scalar N_pool   = `npool'
    return scalar k        = `k'
    return scalar kth_dist = `kth'
    return scalar median_dist = `med'
    return scalar max_stddiff = `maxsmd'
    if `caliper' > 0 return scalar caliper = `caliper'
    return local  peerpick_cmd `"`pp'"'
    return local  metric  "`metric'"
    return local  treated `"`treatval'"'
    return local  covariates "`covs'"
    return local  pretrend "`pretrend'"
    return local  strata  "`strata'"
    return local  dists   "`dists'"
    return local  twins   `"`twins'"'
    return local  prune_text `"`ptext'"'
    return local  checks  "`checks'"
    return local  checks_text `"`ctext0'"'
    if `haveB' return matrix balance = `B'
    return matrix status = `ST'
    return matrix prune  = `PR'
    if `ns' > 0 return matrix stability = `S'
    if `panel' {
        return local window "`w0' `w1'"
        return local outcome "`outcome'"
    }
end


* ---- ledger file (the 0.2.1 layout) -------------------------------------------
program define _tm_save
    version 16.0
    syntax [varlist(default=none)], saving(string asis) id(varname) rank(varname) ///
        treated(string) metric(string) showtab(integer) [strata(string) caliper(real -1)]
    gettoken fname sopts : saving, parse(",")
    local fname = strtrim(`"`fname'"')
    local replace = (strpos(lower(`"`sopts'"'), "replace") > 0)
    local ext = lower(substr(`"`fname'"', -4, .))
    if "`ext'" != ".csv" & "`ext'" != ".dta" local fname `"`fname'.dta"'
    preserve
    quietly keep if `rank' < .
    quietly keep `id' `rank' `varlist' `strata'
    rename `rank' twin_rank
    label variable twin_rank "0 = treated unit; 1 = nearest twin"
    quietly gen str80 tm_treated = `"`treated'"'
    quietly gen str20 tm_metric = "`metric'"
    quietly gen str244 tm_covariates = "`varlist'"
    quietly gen str80 tm_strata = "`strata'"
    quietly gen double tm_caliper = cond(`caliper' > 0, `caliper', .)
    quietly gen str11 tm_date = strtrim("`c(current_date)'")
    sort twin_rank
    if "`ext'" == ".csv" {
        if `replace' export delimited using `"`fname'"', replace
        else export delimited using `"`fname'"'
    }
    else {
        label data "peermatch shortlist for `treated' (`c(current_date)')"
        note: peermatch shortlist for `treated' on `c(current_date)': metric `metric'; covariates `varlist'; strata `strata'
        if `replace' quietly save `"`fname'"', replace
        else quietly save `"`fname'"'
    }
    restore
    if `showtab' display as text `"shortlist written to {bf:`fname'}"'
end
