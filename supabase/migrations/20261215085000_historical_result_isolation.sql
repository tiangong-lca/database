-- Historical correction isolation. These SHA-256 values identify new
-- namespaces only. Raw object keys and owner identities stay outside Git.
-- The service uses explicit snapshot IDs after checking the original result.
do $isolate$
declare
  snapshot_paths constant text[] := array[
    '03c52943e233072d1d24267265c8264c77f7b18abd67244b2d7e9928c4977224',
    '04bb9eac46f83910206bdc55590eb0d50f2489e7b503a0645d5dec1bdb67ed2d',
    '06bce9915fb0f1a2023d55cfe373f4a806e47490291d44a9cf48582dbbb51062',
    '09800c699e5eb16a58fc5fe78b70b6ddb483e228eef14119979baa4764ed19a5',
    '0d11f5faedca833945036561fde18bc7c3a197b737835e97ac0cd51e8b981d30',
    '0f4d8f95e6274cef89af91e1b64557f480cd2ea665936bc3a2d583322acc6279',
    '0faedfeaea0e4c858499ef8920ddc97d811de73cddea6b15c8eb1a985a4cd543',
    '135ee800e2c151767d75f4a482400a6595cf92dc99a74f718a8552c44035e6f3',
    '1511286f742d0617d9ef8a2f2cbb627251d08f3912aa44e4671eb39490d96995',
    '15b0e2bd0fd79f5765a37280950e22b7f898a914ff9b98ddc4dc7ebebc891e5e',
    '15e5c38fdb7c06451092c6f64136dd30b45dabd96be58facebe1bcb69df946b1',
    '18ff969d27e93d1bcd8b01ee0c3a0cd5c13746558f888dc3e1aa0fcb5e47d1b4',
    '1a7618f63116bd1a2c3f36457a3330fa6b7326336d692d43b4e138ca4b5db2b4',
    '1a8ae6b9b15da177929cc685cb8f5960e7e5ee9394dc8ec9611e0cb53b14fb91',
    '1b3bcdb30c57bf9546086c20bfb778d7f6f29532a59dd0ff889ed006f4c6e673',
    '1c1b3ac6249f84d45dff5b7008ffaadfc1ec59fe9353e0f3411fdf81244f478e',
    '1c88103491ada402fec0147a474163f66988cda236ca0bcd1f554d69ba244d82',
    '1de33b5adcf1363e0063c79e83600362f63195f78c8c64a692b1c613ce4db7d9',
    '1f0b5bc590c2cf016828890c0cc1620c5d66e4fa70150ff7c287fb7ca07fc447',
    '1f5d51eae70d0738fb061e1087accdd1e7877ed9ab0465348fb16a45ad1c173f',
    '20ab7a28e3ad922ed5552a33a543aec1ffd9d3e4b6988430bda387a4a577c6dc',
    '24e1d55240d92aa62c66233cb9f87293f4a26b32d88ba2a8e12734c0862814f9',
    '2c2b7807d6feadf0f35c9812628ca1b03039bbc579210a4aca20019ef4c83b97',
    '337d0b682c3bd78497599a53dffc273dedd2a3a3a996b9a21725893fddf61081',
    '37366fa9740fa172948fdeb05e7d82f9f1f169331ecc516f3e6de55bc50fff10',
    '384b3c1b9a1737b8ec5950bfbfdc55dbf078933e81c0eea293de78cf75e34730',
    '3f9c58dbd8c41aa11a72513736fe12f70acfc02a4392e1e6a6d164d6f150fc68',
    '40c51808230f8e2d30a5c2e3e20819853d61f90fc0c184a58253d2409650dc19',
    '41efb7fe0858227077340f4ec7d292718b1421b68d7d995a1f2e4025c893cbc6',
    '4717c54229bfebc53edf770f7a845586cd57aba3dece680ece60de9e9cc2a451',
    '4af18d7209c143707e0de4f1495da057fbd898bc62b18bb5e3c009eaf0b10a95',
    '4b29b34ea5fee97aac2afc1f5e96bce30d99695f0d993802a3daf091434e1217',
    '4cd3ef1a62001bbda00a3ffe4cad9ffd04dbc57bc10c0aa32a882f05544bdb87',
    '4d8fcaf1674c302e02bb35700cbeb836230d83c8b9bd32e9a1bf4fc1195517c9',
    '4f3a37ab3b6a38c32d39a5d5bfa33796161f6e18a5dccff04775ff9524e6bf2a',
    '50e773953b2f9ea1167fd4a3480587a2a2258aa2c297d83f3a2800dd76618783',
    '521ad2f18ffe7e7615f7c4b1cb3e159b02f48c7204f04f6b1e9e05582c4fd3ab',
    '525016f27d4dfa3311da667fd20d34518b7997e7c7c5b32dfc88d94318be67ca',
    '52be74a72b1814aa1b3d6c1c978ecd8b3d662f089dc419af59f7e6f82515609d',
    '531578fd364a5ce14b348fa8acc70a1f40381dd1cbcd5584e74d4247ef8fafd2',
    '57e5d7896f3724b1b761196fe44f81cb2713d48984814c1f78ac82baa9fe6b58',
    '589a3cb3f4eff1d63419d8c7a3f068811980d529df5520cc779924634cfc485a',
    '5a9e93a19601621b25ec10a71abecf6ac5079478f7a1b1c7b888f73445124be2',
    '605759538a7f42f632d0f5f2189ef2beebf66f36887e5d2a6511afc1f70c6c01',
    '61050f1f838e9d1b2e17594b749516826687e75e32baa6031d173cb196c2ee7f',
    '621c85ba8d9284a2d07388a2ca281560da73554cc850c53900035fdb6b93f574',
    '652138ad57626b6a6c1bbf0e2cbe69127a2578753f68eb6c09c6a14751cadeaa',
    '66bd9b14a360e488803cb5f5799fcece6eb00631bb42e2da02486e3b0e44266d',
    '66d72d3630f77b865dd75c25031d700439033dae504a8c9cd4e8d9d75cce8776',
    '6731499a535903f439751dcb4096ec3ea25e713530ebe3a2460b44fc0326536b',
    '6c0f5c1d38f80b3b650f9934c6a7a869a82bdc7d9e24ab182c22543e8cce3468',
    '70324350ffcde02720ce1b2c9b658c56a8124dd76d4bb689ef6f8ddb2b657297',
    '70e51c020314bbf87a960110a94cd1f4e16bc3f7ab3b69cd829aa44d491b5434',
    '75dddf7f9c89ff114eaef50c8ad1c84e5f8b36ab419cd39db72967676714740e',
    '762560a8156955c48d1c699076f4f8ffbe44028e253c47a5bd8904850adaa7b5',
    '7d9f6232aaa46a75df4f0c859f5bc014601d36771a6be8d3578cb643b9edb658',
    '7e5ac04eccf152eba9809c8aba9cc08920ee4f75a9e5d773077ae244a9c41936',
    '7f033d60b7176ac9db0ded0ed447cf59e6323a5d84c4fa22a9a79f9bad67d704',
    '809ccf02f15f6851c12693a29bdc84242963938f4408afe1c17590ecf5fa137a',
    '83356a22004eae2978f98c5bc18dcb3e2cbdafa135f921d70214812d77935b35',
    '833f7975f60fdd8f1d9c32f806753618e6f44693832427c07866a46fe0f5bc2c',
    '83e52628eb36cbbc81b2e62522dfb955ae0b87e272d43589988ed9354311d412',
    '84fa5c85f8f2283fc14c297d9fcd18cb3376a12583ceca8b1143526608b26b62',
    '8657d4ecf15f78b9f75d36c79b7f796ecf895b3d9547e194f2e2a6ed97c95132',
    '86be17555bf2328913b3ece1d15f84f5185bda78218bb3d1c6746ee4fdf8e25d',
    '881acd0cee88662329bcdf08239c056d5a681a105aa6e0971f02a28e4db46cdb',
    '8d17cf3789bd77f3cdc105788960b2d782eb3d7fde6eaf26fdd2cdb7424f2b0d',
    '8d88cbdb556de79ec0e188899ec2b3da22e7716506ca94fc6a9b2c46874a2494',
    '8e34fe045ed6a00af5de0e3be5b781613b50231108a7d6c554645a95c8a4eaf2',
    '8e8f8603e39c9fd994a20334bd7063a6acc4a0249f357aba441de26567534431',
    '8e98079334a43001087705ad49171399c64e2dfed180fb40c4390898a94f64ff',
    '92dc3c04e7e7d710959441684a8fee683af68e6b5098d94e78124e2e2fc7a532',
    '9862c7338138e05a8050b457d659d9c7d875b3b33f2c4b02f8edc9c86bfcd7e6',
    '9a742d47215b084a2490e63834626a7ae0f6fd0dd0cb7b619e775d1a3a03b95d',
    '9e73cb3e4345b28c836ef3d33011dfbc39142234fd412f8c61d5495d01639bc8',
    '9eb55ad5c95181e15684d62918ea367f49402589c66f4fa364a0c0c5d2cab747',
    'a56a781c67f29e73aeccc3ad9b3fa6ff19ea9ebb37e94a956ddc0bab2a748be5',
    'aa932423665d86c0e5e5f867d49bf7927900b66c9e156b6d681825656ab112a6',
    'afa98e99f2cec255734894efbfcba4081a837b3c5070e323b31f64d84308b87a',
    'b05dab9007165c6b49da0cc4efe42fa64fda3e31285d1d07424fb2964c139472',
    'b05e6375a4658392458baba500ad18adbbab0ef2459a7c72eca6e909c9d3ba23',
    'b356af26588342cb0bf91ce6a8fc9a2aac604c7d2caa348086b5608a4d75e276',
    'b6e45e6b51a89b0475160f2e873555dd7c3059516bdf20dde8c47991b25ddd65',
    'b85a81d6d02d3aa218f6b13b6303b038b97ea5d8582c3fdf40d4214a26774b3e',
    'b895f4299e876192ea75a36675b76e4850a020343eacf79dae287fca0b0a8c24',
    'b8ac8f44966221fe59fae27f3b3ae56aa09f9acd5f80a561c2928649b72e5395',
    'b93b16bc7730723bb6b8d1f9369b5e379baa2287a8ffdd271ac6bfe01b317902',
    'bbddd36c8bc675306a1e421da51c9219f38ffca7f2e69bc81b2b63f7e5c982d1',
    'bcb40f6c047cdc9f321009f2b55002762676cc54d6fa16b65c8e5a1820922528',
    'beb330c5c5d15e6d1f1aa0953fca6c9452530fcbe16300573bead0b6c6e86ccd',
    'c07e2f08e93158167ba8f50a55ac02e05f903ed624a15d080cb33ee37cb9ad1b',
    'c16de6f71270fb768234841746068eebf2696e24e34c1a3115dc263eefd2220d',
    'c385551bb030ccd8f7a8408eb2194203ee15ac709a387eb3b19c1f07041eead4',
    'c5d3d6fc2359d3c4c2db44add594edc39e574ab05a02d4fd549f51b080741748',
    'c77d80405f94b61e4aa6b3c76bbf9cbaef583f26712da859d186bdf5b3e3875c',
    'cb582892fe8af18242ad164a65efca7be271bb2e101436844aaad36ae5cdf117',
    'cdc827241069014ff8fc8fabbfbc90b1b9bf81159649fb7f476be7bf5e90d8f7',
    'cfb6646c68bb0cd2d0f90fb69506a8e5716e5f9c6513a76bc0fe0a755ceffa11',
    'd511925eb4a1d321219af7c11dd54f0ccd0ea2d537022388d46c5d618495dae6',
    'd75fe9e6c080ef9050470928a0bef3cfbbd9dfa715b9d12579318042674b3a4c',
    'd7b3bff3e5d6e7435db11c70556286601083f40b1ddd9f7ee44529cab5cffd82',
    'da89398eba9c21af5540540c6dac23605ea1c35d3cd09fb000c271618b59d4be',
    'de0049098556dc184440b22ab01ee789ba2dec77fb5bb2a640113e897c3cd973',
    'e08e9a20cafcff4af3b99a51dc76088263c125f3ec2e8da03338e920e82904d5',
    'e1ef83754451915cb20e3b1361560ca27802dc9efce9d2d2dcfe7b3338226880',
    'e3652bdd8ef44a435f2c513c66bb57eaf03abd4ff2c0c6d8d5e28f39f08c61e4',
    'ecb0c76034c2e273bc1637b56e8ecd29e1885ad8d7d3473562c52774ce0719a2',
    'ecccadc38ec46df86e2764d195aac005ade131bc7f1a504b1d68c0729132c476',
    'eea5954fe4e3dd2feccf2d45d8225ec9700ea7ad2cd18fe70e824049805f8fc2',
    'f7526024552b6219dda1c3623f90e125c88ba3d103e22248ce3d32e3788409d6',
    'f889e4ed8128ab7a65354b4e67b9aaff561f7349241aff3b226734aeddeb9053',
    'f8f52cf322638d08e7c03cd0502a057f6e7bc219f26a5a4301723f385ad9f97d',
    'f905283b3f01191ab5a63323ca20355c0b6c3a8d56e7f6f423f55736759be039'
  ];
  bundle_paths constant text[] := array[
    '090409f9e9ec9f41a42482ae9eab8949323bc63876f793a119339580a2c9cc5c',
    '0c4175faa00479586d6d825ddc1a09cc49cccc349ef5a88714a3eabcf29a28cd',
    '2208914a87505efc4ffc4f9397471df7a9e4a0c6644ba2fb135e0b9077083f0b',
    '25d13bb15634571093ad7ec5fb8b5ea7ecc9ae92aa27679b25fd44bc6a9ec148',
    '27d889c2716351f06b90024045958a62e8f306bcd9a31ffea4a1d3fea9aae88c',
    '2c5af34a6b49097a1427939d9c17744512b7e8ba64d2405395d2c91fcd4f0050',
    '3e2e3595b4edbec4652a620efb6a9e05dbcfc3834c74528105f4fb2e09cf4dcb',
    '49c67192b2ffd22cc2d4d045284a8cafd1a4dcccf9245476d14f05918e280263',
    '4abb2835fb6ca9e3e9cc10a5ada5172592c57530fd016c6ed3e49e0d28d891a4',
    '4ac25f70e7dc5fe0a8081be780ac6b83e99a729e84b71ac18ce60253fd954552',
    '5bd83a3cc96e9712d3235775a898e13b01d7698db66f5b94d257db480535edee',
    '61e1d70e66258b8a64580757406e0456230556748cf5c3328ff248e430edeb79',
    '62d60baba08563332e47847103b89ad93bf62ad829c07d32d260648944912aad',
    '6604afa7b0ff4c6b4cc9d902fd519452835ac135367c37b6cf6cf217dede356d',
    '6b9a9c5b10bf62d259a46c890d1fa35b586f9e0324bccdcc63b1217e882d421a',
    '7a454b1128165adda90376026a1bfa0b4a7293f0a34f9d8632ee13cf0dff2994',
    '836621d95d188a0e5ea9622bed2f3e88ad3b4072bbd88b56af917e1520444dc5',
    '85698c833c93ad6fa0cfd1f86735671e7e59ab412962703002ee5bde4de4abe4',
    '8d40960eaa36f622361a26e06e860b7e9017056bcb2f79496ce6f5b5341b4842',
    '8da220af9a2e28dde05b7234c65b6ff2589f0bd0e24e53c1c484c64f34a2e210',
    '983506a86bee4121fb0d218cc65decde4b6ad527dfbc7157afb4cf288f81e11d',
    '991c7e4027c73939a10dffc935ced63bf0cd9373d664f711ee7963909f643b5b',
    '9b485d73dd7c552007a6f3894a3194589dd7fcd400d82b16a9a07a0bda03c80b',
    'a6972a687cc64dbb8440f067ebb1c1eae537f1e84da96c5cb34c4bb839897f81',
    'a93af9419d45397ec89881a37e3562cd5f4d80dbce8ae9b79683bc8624c828aa',
    'adb414df513eabe387c98e00446793634b4f24f4e604cf43faa1945ad4f6ffcd',
    'adea684a964f752e26f8ba0b27a0e3b7b0c45e3c9449efcf5d4b932b7e45be1e',
    'b3a00baa8e50de2d0e35ba600789f5a1dfc0149fc0efc2f0e737c382cde7d3dd',
    'b63bfccf6f0626b0d56912949bcebceb545791eaaf3295b136224c05be0a2838',
    'b71b89ed00f423f9e01adb0af96569373c3eea78aa2ae9e7db7260a8b943af79',
    'bae0190b54df60c7d64fa255365852191c75c3648c35e28e0612f4932b381641',
    'be7722c6048ab8fffbdf592589f41fdf3e9e5d12f9c1ca68fd6c7549c0bf2a48',
    'c8689d00fd0fbe28b7c029a4ce6f1a1315f14763cd79e5037cf19512ddfbaebd',
    'cac71526d26e694b7a9da9b0550137ff4eda697ba8544aac936214527ead1653',
    'd021e356fcf50be21f48ae2fb9dca0ed84a95bc6dff6170b742f44cad46b0b9c',
    'd247927c8ae0165dec31e8defa58ae6b52b224056ef1f889dd0403d7fe12ba12',
    'dbc76750dbc7ac87cab08dfdf845c934278bc79be474d43d9059a24c5581532f',
    'dd6bf7e85855de9e2903d28489a6ded6c751e73629141513286b5bed4b5d88af',
    'ed05211cf6045a995e022e65b0023b2dd687a39ce93c480b30977b0664ea8eda',
    'fc20b8d74cf1d95f3be9190f3baba72a4bdd508cd1bd79cd43a4f2233382edcd'
  ];
begin
  if (select count(distinct d) from unnest(snapshot_paths || bundle_paths) d
      where d ~ '^[a-f0-9]{64}$') <> 153
     or cardinality(snapshot_paths) <> 113 or cardinality(bundle_paths) <> 40 then
    raise exception 'Invalid historical namespace inventory';
  end if;
  if not (select relrowsecurity from pg_catalog.pg_class where oid = 'storage.objects'::regclass)
     or (select encode(sha256(convert_to(prosrc, 'UTF8')), 'hex') from pg_catalog.pg_proc
         where oid = 'api.svc_lca_snapshot_candidates(text,uuid,jsonb,integer)'::regprocedure)
        is distinct from '9b1681f52ce5883e8670a41e0d1156c7fba2db26583fdee8511ebf6c21bce7c2' then
    raise exception 'Historical isolation requires the reviewed snapshot reader and Storage RLS';
  end if;

  -- An ALL policy applies the USING predicate to new rows as well as reads.
  -- A restrictive policy adds no access, even alongside a bucket-wide grant.
  execute format($policy$
    create policy lca_reserved_history_objects on storage.objects
      as restrictive for all to anon, authenticated
      using (case
        when bucket_id = 'lca_results' and split_part(name, '/', 1) = 'lca_results'
             and split_part(name, '/', 2) in ('snapshots', 'calculation-bundles')
        then encode(sha256(convert_to(
          split_part(name, '/', 1) || '/' || split_part(name, '/', 2) || '/' || split_part(name, '/', 3),
          'UTF8')), 'hex') <> all (%L::text[])
        else true end)
  $policy$, snapshot_paths || bundle_paths);

  -- Keep the existing signature, security context, ACL, sorting and limits.
  -- Filter before LIMIT so the historical cohort cannot displace a fallback.
  execute format($reader$
CREATE OR REPLACE FUNCTION "api"."svc_lca_snapshot_candidates"("p_scope" "text", "p_snapshot_id" "uuid" DEFAULT NULL::"uuid", "p_process_filter_contains" "jsonb" DEFAULT NULL::"jsonb", "p_limit" integer DEFAULT 100) RETURNS "jsonb"
    LANGUAGE "plpgsql" STABLE SECURITY DEFINER
    SET "search_path" TO ''
    AS $$
declare
  v_scope text := lower(btrim(coalesce(p_scope, '')));
  v_limit integer := greatest(1, least(coalesce(p_limit, 100), 100));
  v_rows jsonb;
  v_calculation_fingerprint text;
begin
  if v_scope not in ('full_library', 'data_product') then
    return jsonb_build_object('ok', false, 'code', 'INVALID_LCA_SCOPE', 'status', 400);
  end if;

  select fingerprint into v_calculation_fingerprint from private.lca_active_calculation_contract where singleton;

  with candidates as (
    select
      snapshot.id,
      snapshot.scope,
      snapshot.process_filter,
      (v_calculation_fingerprint is null or coalesce(snapshot.process_filter->>'calculation_fingerprint' = v_calculation_fingerprint, false)) as calculation_current,
      snapshot.source_hash,
      snapshot.created_at,
      artifact.id as artifact_id,
      artifact.artifact_url,
      artifact.artifact_sha256,
      artifact.artifact_byte_size,
      artifact.artifact_format,
      artifact.process_count,
      artifact.flow_count,
      artifact.impact_count,
      artifact.snapshot_index_sha256,
      artifact.snapshot_build_contract_hash,
      artifact.effective_scope_hash,
      artifact.data_snapshot_token,
      artifact.closure_bundle_hash,
      active.snapshot_id is not null as is_active
    from private.lca_network_snapshots as snapshot
    join lateral (
      select candidate_artifact.*
      from private.lca_snapshot_artifacts as candidate_artifact
      where candidate_artifact.snapshot_id = snapshot.id
        and candidate_artifact.status = 'ready'
      order by candidate_artifact.created_at desc, candidate_artifact.id
      limit 1
    ) as artifact on true
    left join private.lca_active_snapshots as active
      on active.scope = v_scope and active.snapshot_id = snapshot.id
    where snapshot.status = 'ready'
      and (
        (p_snapshot_id is not null and snapshot.id = p_snapshot_id)
        or (
          p_snapshot_id is null
          and snapshot.scope in (v_scope, 'full_library')
          -- Only explicit service lookups may resolve the reserved snapshots.
          and encode(sha256(convert_to('lca_results/snapshots/' || snapshot.id::text, 'UTF8')), 'hex')
              <> all (%L::text[])
          and (
            p_process_filter_contains is null
            or coalesce(snapshot.process_filter, '{}'::jsonb) @> p_process_filter_contains
          )
        )
      )
    order by
      calculation_current desc,
      case when p_snapshot_id is not null then 0 when active.snapshot_id is not null then 0 else 1 end,
      snapshot.created_at desc,
      snapshot.id
    limit v_limit
  )
  select coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
    'snapshotId', id,
    'scope', scope,
    'processFilter', process_filter,
    'sourceHash', source_hash,
    'createdAt', created_at,
    'isActive', is_active,
    'calculationCurrent', calculation_current,
    'artifact', jsonb_build_object(
      'artifactId', artifact_id,
      'artifactUrl', artifact_url,
      'artifactSha256', artifact_sha256,
      'artifactByteSize', artifact_byte_size,
      'artifactFormat', artifact_format,
      'processCount', process_count,
      'flowCount', flow_count,
      'impactCount', impact_count,
      'snapshotIndexSha256', snapshot_index_sha256,
      'snapshotBuildContractHash', snapshot_build_contract_hash,
      'effectiveScopeHash', effective_scope_hash,
      'dataSnapshotToken', data_snapshot_token,
      'closureBundleHash', closure_bundle_hash
    )
  ))), '[]'::jsonb)
  into v_rows
  from candidates;

  return jsonb_build_object('ok', true, 'data', v_rows);
end
$$;
  $reader$, snapshot_paths);
end
$isolate$;
