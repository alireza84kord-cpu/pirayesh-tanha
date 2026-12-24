const form=document.querySelector('#bookingForm');
if(form){
 const date=form.elements.date;
 const localToday=()=>new Date(Date.now()-new Date().getTimezoneOffset()*60000).toISOString().slice(0,10);
 date.min=localToday();
 form.addEventListener('submit',e=>{
  e.preventDefault();
  const data=Object.fromEntries(new FormData(form).entries());
  const bookings=JSON.parse(localStorage.getItem('pt_bookings')||'[]');
  const automatic=localStorage.getItem('pt_approval_mode')==='auto';
  bookings.push({...data,id:Date.now(),status:automatic?'تأیید شد':'در انتظار تأیید',createdAt:new Date().toISOString()});
  localStorage.setItem('pt_bookings',JSON.stringify(bookings));
  document.querySelector('#formMessage').textContent=automatic?'درخواست شما در نسخه آزمایشی به‌صورت خودکار تأیید شد.':'درخواست شما ثبت شد؛ پس از بررسی آرایشگاه تأیید می‌شود.';
  form.reset();
  date.min=localToday();
 });
}