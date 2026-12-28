# Read Metro SP infrastructure data

Reads
[line_infrastructure_monthly](https://viniciusoike.github.io/metrosp/reference/line_infrastructure_monthly.md),
the reported station counts and line lengths for METRO-operated Lines 1,
2, 3, and 15. Dates are observed monthly snapshots, with gaps; they do
not imply continuous monthly coverage. The reader uses the same GitHub
releases and cache as
[`read_metro_demand()`](https://viniciusoike.github.io/metrosp/reference/read_metro_demand.md).

## Usage

``` r
read_metro_infrastructure(
  source = c("auto", "cache", "remote", "bundled"),
  vintage = "latest",
  cache = TRUE,
  quiet = FALSE
)
```

## Arguments

- source:

  Where to read from.

  - `"auto"` (default) uses the cache, downloads when it is stale or
    empty, and falls back to the bundled snapshot with a warning if the
    download fails. When a stale manifest cannot be refreshed, it reads
    the cached copy with a warning instead.

  - `"cache"` reads only what is already on disk and errors otherwise.

  - `"remote"` downloads and errors if that fails.

  - `"bundled"` reads the frozen snapshot and never touches the network.

- vintage:

  Which published batch to read. `"latest"` tracks the rolling release;
  a year-month string such as `"2026-09"` reads the last batch published
  in that month. A month's batch can be republished until the month
  ends, so a monthly vintage is revisable rather than an exact pin.

- cache:

  Whether to store downloads in the persistent cache. Set to `FALSE` to
  use session-temporary storage instead.

- quiet:

  Whether to suppress progress messages.

## Value

A data frame. See
[line_infrastructure_monthly](https://viniciusoike.github.io/metrosp/reference/line_infrastructure_monthly.md)
for the columns, which are identical across sources.

## Details

Vintages published before this dataset was added do not contain it, and
reading one is an error.

## See also

[`read_metro_demand()`](https://viniciusoike.github.io/metrosp/reference/read_metro_demand.md)
for passenger demand,
[`read_metro_service()`](https://viniciusoike.github.io/metrosp/reference/read_metro_service.md)
for train service, and
[`metrosp_cache()`](https://viniciusoike.github.io/metrosp/reference/metrosp_cache.md)
for cache management.

## Examples

``` r
# The bundled snapshot, read without touching the network.
head(read_metro_infrastructure(source = "bundled"))
#> # A tibble: 6 × 9
#>   date        year line_number line_name line_name_pt metric       metric_name  
#>   <date>     <int>       <int> <chr>     <chr>        <chr>        <chr>        
#> 1 2017-10-01  2017           1 Blue      Azul         extension_km Current Line…
#> 2 2017-10-01  2017           1 Blue      Azul         stations     Stations     
#> 3 2017-10-01  2017           2 Green     Verde        extension_km Current Line…
#> 4 2017-10-01  2017           2 Green     Verde        stations     Stations     
#> 5 2017-10-01  2017           3 Red       Vermelha     extension_km Current Line…
#> 6 2017-10-01  2017           3 Red       Vermelha     stations     Stations     
#> # ℹ 2 more variables: metric_name_pt <chr>, value <dbl>
```
