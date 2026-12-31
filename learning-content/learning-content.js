// Amazing School Connect — secure Learning Hub client.
(() => {
  const $ = (id) => document.getElementById(id);
  const client = () => window.schoolSupabase;
  const profile = () => window.schoolProfile;
  const safe = (v) => String(v ?? "");
  const el = (tag, text, cls) => { const n=document.createElement(tag); if(text!==undefined)n.textContent=text; if(cls)n.className=cls; return n; };
  const showStatus = (id,msg) => { const n=$(id); if(n)n.textContent=msg; };
  const setBusy = (form,busy) => { const b=form.querySelector('button[type="submit"]'); if(b)b.disabled=busy; };
  const active = () => !!(client() && profile() && profile().is_active);
  async function lookupIds(className,subjectName,termName){
    const c=client();
    const [cl,su,te]=await Promise.all([
      c.from("school_classes").select("id,name").eq("name",className).eq("is_active",true).maybeSingle(),
      c.from("subjects").select("id,name").ilike("name",subjectName).eq("is_active",true).maybeSingle(),
      c.from("academic_terms").select("id,name,academic_year").eq("name",termName).eq("is_active",true).maybeSingle()
    ]);
    if(cl.error||su.error||te.error)throw new Error("Could not look up the class, subject or active term. Ask the administrator to check the school setup.");
    if(!cl.data||!su.data||!te.data)throw new Error("This class, subject or active academic term has not been set up yet.");
    return {class_id:cl.data.id,subject_id:su.data.id,term_id:te.data.id};
  }
  async function loadTeacherItems(){
    const c=client(); if(!active()||profile().role!=="teacher")return;
    const {data,error}=await c.from("learning_content").select("id,content_type,title,topic,status,created_at,class_id,subject_id,term_id").eq("teacher_user_id",(await c.auth.getUser()).data.user.id).order("created_at",{ascending:false}).limit(100);
    const box=$("teacherContentList"); if(!box)return; box.innerHTML="";
    if(error){box.append(el("p","Could not load your saved submissions. Check that the learning-content SQL setup has been applied.","muted"));return;}
    if(!data?.length){box.append(el("p","No shared submissions yet.","muted"));return;}
    const ids={classes:[...new Set(data.map(x=>x.class_id))],subjects:[...new Set(data.map(x=>x.subject_id))],terms:[...new Set(data.map(x=>x.term_id))]};
    const [cs,su,te]=await Promise.all([
      c.from("school_classes").select("id,name").in("id",ids.classes),
      c.from("subjects").select("id,name").in("id",ids.subjects),
      c.from("academic_terms").select("id,name,academic_year").in("id",ids.terms)
    ]);
    const map=(arr)=>Object.fromEntries((arr||[]).map(x=>[x.id,x]));
    const cm=map(cs.data),sm=map(su.data),tm=map(te.data);
    data.forEach(item=>{
      const card=el("article",undefined,"item");
      card.append(el("strong",item.title+" · "+item.topic));
      card.append(el("p",(cm[item.class_id]?.name||"Class")+" · "+(sm[item.subject_id]?.name||"Subject")+" · "+(tm[item.term_id]?.name||"Term")+" "+(tm[item.term_id]?.academic_year||"")));
      card.append(el("span",item.status.toUpperCase(),"tag"));
      box.append(card);
    });
  }
  async function submitTeacher(form,type){
    if(!active()||profile().role!=="teacher"){showStatus("loginStatus","Please sign in with the authorised Teacher account.");return;}
    setBusy(form,true);
    try{
      const note=type==="note";
      const className=$(note?"teacherNoteClass":"teacherQuestionClass").value;
      const subjectName=$(note?"teacherNoteSubject":"teacherQuestionSubject").value.trim();
      const termName=$(note?"teacherNoteTerm":"teacherQuestionTerm").value;
      const topic=$(note?"teacherNoteTopic":"teacherQuestionTopic").value.trim();
      const refs=await lookupIds(className,subjectName,termName);
      const args=note?{
        p_class_id:refs.class_id,p_subject_id:refs.subject_id,p_term_id:refs.term_id,
        p_content_type:"lesson_note",p_title:topic,p_topic:topic,
        p_body:$("teacherNoteBody").value.trim(),p_question:null,p_options:null,p_answer_index:null,p_explanation:null
      }:{
        p_class_id:refs.class_id,p_subject_id:refs.subject_id,p_term_id:refs.term_id,
        p_content_type:"mcq",p_title:topic,p_topic:topic,p_body:null,
        p_question:$("teacherQuestionText").value.trim(),
        p_options:[$("teacherOptionA").value.trim(),$("teacherOptionB").value.trim(),$("teacherOptionC").value.trim(),$("teacherOptionD").value.trim()],
        p_answer_index:Number($("teacherCorrectAnswer").value),
        p_explanation:$("teacherQuestionExplanation").value.trim()||null
      };
      const {error}=await client().rpc("submit_teacher_learning_content",args);
      if(error)throw new Error(error.message.includes("not assigned")?"You are not assigned to this class, subject and term. Ask the administrator to assign it first.":"Submission failed. Confirm the new database setup is applied and try again.");
      form.reset();
      alert("Submitted to the school administrator for review. Students cannot see it until it is approved and published.");
      await loadTeacherItems();
    }catch(e){alert(e.message||"Could not submit this content.");}
    finally{setBusy(form,false);}
  }
  async function adminQueue(){
    const box=$("adminLearningReviewList"); if(!box)return;
    if(!active()||profile().role!=="admin"){box.replaceChildren(el("p","Sign in as administrator to review submissions.","muted"));return;}
    box.replaceChildren(el("p","Loading submissions…","muted"));
    const c=client();
    const {data,error}=await c.from("learning_content").select("id,content_type,title,topic,status,created_at,class_id,subject_id,term_id,teacher_user_id").in("status",["submitted","approved"]).order("created_at",{ascending:true}).limit(100);
    if(error){box.replaceChildren(el("p","Could not load the review queue. Check that the migration has been applied.","muted"));return;}
    box.innerHTML="";
    if(!data?.length){box.append(el("p","No teacher submissions are waiting for review.","muted"));return;}
    const ids={classes:[...new Set(data.map(x=>x.class_id))],subjects:[...new Set(data.map(x=>x.subject_id))],terms:[...new Set(data.map(x=>x.term_id))],teachers:[...new Set(data.map(x=>x.teacher_user_id))]};
    const [cs,su,te,pr]=await Promise.all([
      c.from("school_classes").select("id,name").in("id",ids.classes),
      c.from("subjects").select("id,name").in("id",ids.subjects),
      c.from("academic_terms").select("id,name,academic_year").in("id",ids.terms),
      c.from("profiles").select("id,full_name").in("id",ids.teachers)
    ]);
    const map=arr=>Object.fromEntries((arr||[]).map(x=>[x.id,x]));
    const cm=map(cs.data),sm=map(su.data),tm=map(te.data),pm=map(pr.data);
    data.forEach(item=>{
      const card=el("article",undefined,"item");
      card.append(el("strong",item.title+" · "+item.topic));
      card.append(el("p",(item.content_type==="mcq"?"Multiple-choice question":"Lesson note")+" · "+(cm[item.class_id]?.name||"Class")+" · "+(sm[item.subject_id]?.name||"Subject")));
      card.append(el("p",(tm[item.term_id]?.name||"Term")+" "+(tm[item.term_id]?.academic_year||"")+" · Submitted by "+(pm[item.teacher_user_id]?.full_name||"Teacher")));
      card.append(el("span",item.status.toUpperCase(),"tag"));
      const actions=el("div",undefined,"actions");
      const act=async(decision)=>{
        const comment=decision==="return"?(prompt("Optional feedback for the teacher:")||"Please review and revise."):"";
        const {error}=await c.rpc("review_learning_content",{p_content_id:item.id,p_decision:decision,p_comment:comment});
        if(error){alert("That review action could not be completed. Check administrator access and database setup.");return;}
        await adminQueue();
      };
      if(item.status==="submitted"){
        const approve=el("button","Approve","action gold");approve.type="button";approve.addEventListener("click",()=>act("approve"));actions.append(approve);
        const ret=el("button","Return for edits","action light");ret.type="button";ret.addEventListener("click",()=>act("return"));actions.append(ret);
      }else{
        const publish=el("button","Publish to students","action gold");publish.type="button";publish.addEventListener("click",()=>act("publish"));actions.append(publish);
      }
      card.append(actions);box.append(card);
    });
  }
  function renderPublished(items){
    const box=$("publishedContentList"); if(!box)return;box.innerHTML="";
    if(!items?.length){box.append(el("p","No approved materials have been published for your linked class yet.","muted"));return;}
    const notes=items.filter(x=>x.content_type==="lesson_note");
    const qs=items.filter(x=>x.content_type==="mcq");
    notes.forEach(n=>{
      const card=el("article",undefined,"item");card.append(el("strong",n.title+" · "+n.subject_name));
      card.append(el("p",n.class_name+" · "+n.topic+" · "+n.term_name+" "+n.academic_year));
      const body=el("p",n.body);body.style.whiteSpace="pre-wrap";body.style.marginTop="8px";card.append(body);box.append(card);
    });
    const groups={};
    qs.forEach(q=>{const k=q.subject_name+"|"+q.term_name+"|"+q.academic_year;(groups[k]??=[]).push(q)});
    Object.entries(groups).forEach(([key,questions])=>{
      const card=el("article",undefined,"item");
      card.append(el("strong","Practice test · "+key.split("|").join(" · ")));
      card.append(el("p",questions.length+" published question(s)"));
      const start=el("button","Start practice","action gold");start.type="button";
      start.addEventListener("click",()=>startPractice(questions,card));card.append(start);box.append(card);
    });
  }
  function startPractice(questions,container){
    const stage=el("div");stage.style.marginTop="12px";const answers={};
    const render=()=>{
      stage.innerHTML="";
      questions.forEach((q,i)=>{
        const block=el("div",undefined,"item");block.style.marginTop="8px";
        block.append(el("strong",(i+1)+". "+q.question_data.question));
        q.question_data.options.forEach((opt,j)=>{
          const label=el("label");label.style.display="block";label.style.padding="7px 2px";
          const radio=el("input");radio.type="radio";radio.name="lcq"+i;radio.value=String(j);radio.checked=answers[i]===j;
          radio.addEventListener("change",()=>{answers[i]=j;});label.append(radio,document.createTextNode(" "+String.fromCharCode(65+j)+". "+opt));block.append(label);
        });stage.append(block);
      });
      const submit=el("button","Submit answers","action gold");submit.type="button";submit.disabled=questions.some((q,i)=>answers[i]===undefined);
      submit.addEventListener("click",async()=>{
        submit.disabled=true;
        const {data,error}=await client().rpc("submit_learning_practice",{p_content_ids:questions.map(q=>q.id),p_answers:questions.map((q,i)=>answers[i])});
        if(error){alert("Your practice test could not be marked. Check that your student class link and database setup are complete.");submit.disabled=false;return;}
        stage.innerHTML="";
        stage.append(el("h4","Your score: "+data.score+" / "+data.question_count+" ("+Math.round(data.score/data.question_count*100)+"%)"));
        (data.feedback||[]).forEach((f,i)=>{
          const q=questions.find(x=>x.id===f.content_id);const item=el("div",undefined,"item");item.style.marginTop="8px";
          item.append(el("strong",(i+1)+". "+(q?.question_data.question||"Question")));
          item.append(el("p","Correct answer: "+String.fromCharCode(65+f.correct_answer)+". "+(q?.question_data.options[f.correct_answer]||"")));
          if(f.explanation)item.append(el("p",f.explanation,"muted"));
          stage.append(item);
        });
        stage.append(el("p","Your score has been saved to your practice history."));
      });
      stage.append(submit);
    };
    render();container.append(stage);
  }
  async function loadStudentContent(){
    if(!active()||!["student","parent"].includes(profile().role))return;
    showStatus("publishedContentStatus","Loading published school materials…");
    const {data,error}=await client().rpc("get_published_learning_content");
    if(error){showStatus("publishedContentStatus","Published materials will appear after the administrator completes the database setup and links your class.");return;}
    showStatus("publishedContentStatus",data?.length?"Teacher-approved resources for your linked class:":"No published resources yet.");
    renderPublished(data||[]);
  }
  function onSession(){
    if(!active())return;
    if(profile().role==="teacher")loadTeacherItems();
    if(profile().role==="admin")adminQueue();
    if(profile().role==="student"||profile().role==="parent")loadStudentContent();
  }
  document.addEventListener("submit",e=>{
    if(e.target?.id==="teacherNoteForm"){e.preventDefault();e.stopImmediatePropagation();submitTeacher(e.target,"note");}
    if(e.target?.id==="teacherQuestionForm"){e.preventDefault();e.stopImmediatePropagation();submitTeacher(e.target,"question");}
  },true);
  $("refreshLearningReview")?.addEventListener("click",adminQueue);
  window.addEventListener("school-session-ready",onSession);
  window.addEventListener("load",onSession);
})();