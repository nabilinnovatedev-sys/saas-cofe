-- Real pricing and authorization checks. All fixtures, outbox entries and orders roll back.
begin;
insert into auth.users(id) values('f8610000-0000-4000-8000-000000000001'),('f8610000-0000-4000-8000-000000000002');
insert into public.cafes(id,name,slug,delivery_enabled) values
 ('f8610000-0000-4000-8000-000000000011','Fee test A','fee-test-a',true),
 ('f8610000-0000-4000-8000-000000000012','Fee test B','fee-test-b',true);
insert into public.cafe_branding(cafe_id) values('f8610000-0000-4000-8000-000000000011');
insert into public.staff_profiles(user_id,cafe_id,role,display_name,active,can_manage_products) values
 ('f8610000-0000-4000-8000-000000000001','f8610000-0000-4000-8000-000000000011','waiter','Fee editor',true,true),
 ('f8610000-0000-4000-8000-000000000002','f8610000-0000-4000-8000-000000000011','waiter','Inactive',false,true);
insert into public.menu_categories(id,cafe_id,name) values('f8610000-0000-4000-8000-000000000021','f8610000-0000-4000-8000-000000000011','Category');
insert into public.products(id,cafe_id,category_id,name,price_minor) values('f8610000-0000-4000-8000-000000000031','f8610000-0000-4000-8000-000000000011','f8610000-0000-4000-8000-000000000021','Product',1000);
insert into public.cafe_tables(cafe_id,label,qr_token_hash) values('f8610000-0000-4000-8000-000000000011','Table',encode(extensions.digest('fee-test-table','sha256'),'hex'));
select set_config('request.jwt.claims','{"sub":"f8610000-0000-4000-8000-000000000001","role":"authenticated"}',true);
select public.staff_publish_menu('f8610000-0000-4000-8000-000000000011');
set local role authenticated;
select public.staff_set_delivery_fee('f8610000-0000-4000-8000-000000000011',1500);
do $$ declare v_rows int;begin
 if public.public_get_menu('fee-test-a',null)#>>'{cafe,delivery_fee_minor}' <> '1500' then raise exception 'Live fee not exposed';end if;
 begin
  perform public.staff_set_delivery_fee('f8610000-0000-4000-8000-000000000012',1);
  raise exception 'Cross-café fee edit allowed';
 exception when insufficient_privilege then null;end;
 begin
  perform public.staff_set_delivery_fee('f8610000-0000-4000-8000-000000000011',-1);
  raise exception 'Negative fee accepted';
 exception when raise_exception then if sqlerrm<>'INVALID_DELIVERY_FEE' then raise;end if;end;
 begin
  perform public.staff_set_delivery_fee('f8610000-0000-4000-8000-000000000011',1000001);
  raise exception 'Unbounded fee accepted';
 exception when raise_exception then if sqlerrm<>'INVALID_DELIVERY_FEE' then raise;end if;end;
 update public.cafes set delivery_fee_minor=1 where id='f8610000-0000-4000-8000-000000000011';
 get diagnostics v_rows=row_count;
 if v_rows<>0 then raise exception 'Direct waiter fee update allowed';end if;
end $$;
reset role;
do $$
declare v_items jsonb:='[{"productId":"f8610000-0000-4000-8000-000000000031","quantity":2,"expectedPriceMinor":1000}]';
 v_first jsonb; v_retry jsonb; v_result jsonb; v_id uuid:=gen_random_uuid();
begin
 perform set_config('request.jwt.claims','{"role":"service_role"}',true);
 v_result:=public.create_public_order_internal('fee-test-a',null,v_items,null,gen_random_uuid(),repeat('b',64),'fee-ip','delivery','0612345678',32,-9,0);
 if v_result->>'error' is distinct from 'DELIVERY_FEE_CHANGED' or v_result->>'delivery_fee_minor'<>'1500' then raise exception 'Stale fee accepted: %',v_result;end if;
 v_result:=public.create_public_order_internal('fee-test-a',null,v_items,null,gen_random_uuid(),repeat('c',64),'fee-ip','delivery','0612345678',32,-9);
 if v_result->>'error' is distinct from 'DELIVERY_FEE_CHANGED' then raise exception 'Legacy checkout charged undisclosed fee';end if;
 if exists(select 1 from public.orders where cafe_id='f8610000-0000-4000-8000-000000000011') then raise exception 'Rejected quote created order';end if;
 v_first:=public.create_public_order_internal('fee-test-a',null,v_items,null,v_id,repeat('a',64),'fee-ip','delivery','0612345678',32,-9,1500);
 if v_first->>'total_minor' is distinct from '3500' or v_first->>'delivery_fee_minor' is distinct from '1500' then raise exception 'Fee not charged once: %',v_first;end if;
 perform set_config('request.jwt.claims','{"sub":"f8610000-0000-4000-8000-000000000001","role":"authenticated"}',true);
 perform public.staff_set_delivery_fee('f8610000-0000-4000-8000-000000000011',2000);
 if public.public_get_menu('fee-test-a',null)#>>'{cafe,delivery_fee_minor}' <> '2000' then raise exception 'Fee required republishing';end if;
 perform set_config('request.jwt.claims','{"role":"service_role"}',true);
 v_retry:=public.create_public_order_internal('fee-test-a',null,v_items,null,v_id,repeat('a',64),'fee-ip','delivery','0612345678',32,-9,2000);
 if v_retry->>'idempotent' is distinct from 'true' or v_retry->>'total_minor' is distinct from '3500' or v_retry->>'delivery_fee_minor' is distinct from '1500' then raise exception 'Retry changed original price: %',v_retry;end if;
 v_result:=public.track_public_order_internal(repeat('a',64));
 if v_result->>'total_minor' is distinct from '3500' or v_result->>'delivery_fee_minor' is distinct from '1500' then raise exception 'Tracking lost original fee';end if;
 v_result:=public.create_public_order_internal('fee-test-a',null,v_items,null,gen_random_uuid(),repeat('d',64),'fee-ip','delivery','0612345678',32,-9,2000);
 if v_result->>'total_minor' is distinct from '4000' then raise exception 'New fee not applied';end if;
 v_result:=public.create_public_order_internal('fee-test-a','fee-test-table',v_items,null,gen_random_uuid(),repeat('e',64),'fee-ip','dine_in',null,null,null,2000);
 if v_result->>'total_minor' is distinct from '2000' or v_result->>'delivery_fee_minor' is distinct from '0' then raise exception 'Dine-in charged delivery';end if;
 perform set_config('request.jwt.claims','{"sub":"f8610000-0000-4000-8000-000000000001","role":"authenticated"}',true);
 perform public.staff_set_delivery_fee('f8610000-0000-4000-8000-000000000011',0);
 perform set_config('request.jwt.claims','{"role":"service_role"}',true);
 v_result:=public.create_public_order_internal('fee-test-a',null,v_items,null,gen_random_uuid(),repeat('f',64),'fee-ip','delivery','0612345678',32,-9);
 if v_result->>'total_minor' is distinct from '2000' then raise exception 'Free delivery regressed';end if;
end $$;
set local role authenticated;
select set_config('request.jwt.claims','{"sub":"f8610000-0000-4000-8000-000000000002","role":"authenticated"}',true);
do $$begin
 begin
  perform public.staff_set_delivery_fee('f8610000-0000-4000-8000-000000000011',1500);
  raise exception 'Inactive staff changed fee';
 exception when insufficient_privilege then null;end;
end $$;
reset role;
rollback;
