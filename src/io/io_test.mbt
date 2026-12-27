///|
let burglary_bif : String =
  #|network BurglaryAlarm {}
  #|variable B { type discrete [ 2 ] { T, F }; }
  #|variable E { type discrete [ 2 ] { T, F }; }
  #|variable A { type discrete [ 2 ] { T, F }; }
  #|variable J { type discrete [ 2 ] { T, F }; }
  #|variable M { type discrete [ 2 ] { T, F }; }
  #|probability ( B ) { table 0.001, 0.999; }
  #|probability ( E ) { table 0.002, 0.998; }
  #|probability ( A | B, E ) {
  #|  (T, T) 0.95, 0.05;
  #|  (T, F) 0.94, 0.06;
  #|  (F, T) 0.29, 0.71;
  #|  (F, F) 0.001, 0.999;
  #|}
  #|probability ( J | A ) { (T) 0.90, 0.10; (F) 0.05, 0.95; }
  #|probability ( M | A ) { (T) 0.70, 0.30; (F) 0.01, 0.99; }

///|
test "canonical double formatting determinism across edge values" {
  assert_eq(@io.format_canonical_double(0.0), "0")
  assert_eq(@io.format_canonical_double(-0.0), "0")
  assert_eq(@io.format_canonical_double(1.0), "1")
  assert_eq(@io.format_canonical_double(0.5), "0.5")
  assert_eq(@io.format_canonical_double(0.002084100239), "0.002084100239")
  assert_eq(@io.format_canonical_double(12345.6789), "12345.6789")
  assert_eq(@io.format_canonical_double(-6.17341763598587), "-6.1734176359859")
  assert_eq(@io.format_canonical_double(1.0e-25), "1e-25")
  assert_eq(@io.format_canonical_double(0.0 / 0.0), "null")
}

///|
test "JSON model roundtrip and auto-detection" {
  let net = @io.parse_model_auto(burglary_bif).unwrap()
  let json_text = @io.format_model_json(net)
  let reparsed = @io.parse_model_auto(json_text).unwrap()
  assert_eq(reparsed, net)
}

///|
test "report JSON roundtrip and byte-for-byte canonical determinism across targets" {
  let net = @model.parse_bif(burglary_bif).unwrap()
  let ev : Map[String, String] = { "J": "T", "M": "T" }

  // Validate summary
  let summary = @io.summarize_network(net)
  let val_json = @io.format_validate_report(summary, json=true)
  assert_true(val_json.contains("\"treewidth_upper\": 2"))
  assert_true(
    val_json.contains("\"topo_order\": [\"B\", \"E\", \"A\", \"J\", \"M\"]"),
  )

  // Infer report roundtrip + verify
  let inf = @infer.infer_jt(net, ["B", "E", "A"], ev).unwrap()
  let inf_json = @io.format_infer_report(inf, json=true)
  let expected_inf_json =
    #|{
    #|  "kind": "infer",
    #|  "method": "jt",
    #|  "evidence": {"J": "T", "M": "T"},
    #|  "log_evidence": -6.1734180569195,
    #|  "evidence_prob": 0.002084100239,
    #|  "marginals": [
    #|    {
    #|      "variable": "B",
    #|      "states": ["T", "F"],
    #|      "probs": [0.28417183536439, 0.71582816463561]
    #|    },
    #|    {
    #|      "variable": "E",
    #|      "states": ["T", "F"],
    #|      "probs": [0.17606683840508, 0.82393316159492]
    #|    },
    #|    {
    #|      "variable": "A",
    #|      "states": ["T", "F"],
    #|      "probs": [0.76069203886311, 0.23930796113689]
    #|    }
    #|  ]
    #|}
    #|
  // Exact byte-for-byte snapshot verified on Native, JS, AND Wasm-GC!
  assert_eq(inf_json, expected_inf_json)
  match @io.parse_report_json(inf_json) {
    Ok(InferRep(decoded)) => {
      let vr = @infer.verify_infer_bruteforce(net, ev, decoded)
      assert_true(vr.passed)
    }
    _ => fail("expected InferRep")
  }

  // MPE report roundtrip + verify
  let mpe = @infer.solve_mpe(net, ev).unwrap()
  let mpe_json = @io.format_mpe_report(mpe, json=true)
  match @io.parse_report_json(mpe_json) {
    Ok(MpeRep(decoded)) => {
      let vr = @infer.verify_mpe_bruteforce(net, ev, decoded)
      assert_true(vr.passed)
    }
    _ => fail("expected MpeRep")
  }

  // DSep report roundtrip + verify
  let ds = @graph.d_separated(net, ["B"], ["E"], ["J"]).unwrap()
  let ds_json = @io.format_dsep_report(ds, json=true)
  match @io.parse_report_json(ds_json) {
    Ok(DSepRep(decoded)) => {
      assert_eq(decoded, ds)
      assert_true(@infer.verify_dsep_report(net, decoded).passed)
    }
    _ => fail("expected DSepRep")
  }
}
