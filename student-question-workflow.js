// Amazing School Connect — unanswered student questions and teacher responses.
(() => {
  const $ = id => document.getElementById(id);
  const db = () => window.schoolSupabase;
  const profile = () => window.schoolProfile;
  const node = (tag,text,cls) => { const e=document.createElement(tag); if(text!==undefined)e.textContent=String(text); if(cls)e.className=cls; return e; };
  const status = (id,text,bad=false) => { const e=$(id); if(e){e.textContent=text;e.style.color=bad?"#a12b2b":"";} };
  const active = role => !!(db() && profile() && profile().is_active===true && profile().role===role);

  async function loadStudentHistory(){
    const box=$("studentQuestionHistory");
    if(!box || !active("student")) return;
    box.replaceChildren(node("p","Loading your submitted questions…","muted"));
    const {data,error}=await db().rpc("get_student_question_history");
    if(error){box.replaceChildren(node("p","Your question history is not available yet. The school administrator may need to apply the question-workflow SQL setup.","muted"));return;}
    const rows=Array.isArray(data)?data:[];
    box.replaceChildren();
    if(!rows.length){box.append(node("p","You haven't submitted a question yet.","muted"));return;}
    rows.forEach(item=>{
      const card=node("article",undefined,"item");
      card.append(node("strong",item.subject_name+" · "+item.status.toUpperCase()));
      card.append(node("p",item.question));
      card.append(node("small",(item.term_name||"")+" "+(item.academic_year||"")+" · Submitted "+new Date(item.created_at).toLocaleString(),"muted"));
      if(item.status==="answered"){
        card.append(node("p","Teacher response","tag"));
        const answer=node("p",item.teacher_response);answer.style.whiteSpace="pre-wrap";card.append(answer);
        card.append(node("small","Answered by "+item.teacher_name+" · "+new Date(item.answered_at).toLocaleString(),"muted"));
      } else card.append(node("p","Waiting for your assigned teacher to respond.","muted"));
      box.append(card);
    });
  }

  async function loadTeacherQueue(){
    const box=$("teacherQuestionQueue");
    if(!box || !active("teacher")) return;
    box.replaceChildren(node("p","Loading questions assigned to you…","muted"));
    const {data,error}=await db().rpc("get_teacher_question_queue");
    if(error){box.replaceChildren(node("p","Could not load the question queue. The administrator may need to apply the question-workflow SQL setup.","muted"));return;}
    const rows=Array.isArray(data)?data:[];
    box.replaceChildren();
    if(!rows.length){box.append(node("p","No unanswered questions are currently assigned to your classes.","muted"));return;}
    rows.forEach(item=>{
      const card=node("article",undefined,"item");
      card.append(node("strong",item.subject_name+" · "+item.class_name));
      card.append(node("small","From "+item.student_name+" · "+item.term_name+" "+item.academic_year,"muted"));
      const q=node("p",item.question);q.style.whiteSpace="pre-wrap";card.append(q);
      const field=node("label","Teacher's answer / explanation");field.style.display="block";field.style.marginTop="10px";
      const answer=node("textarea");answer.rows=4;answer.maxLength=4000;answer.placeholder="Write a clear, school-appropriate explanation…";answer.style.width="100%";answer.style.padding="11px";answer.style.border="1px solid var(--line)";answer.style.borderRadius="10px";
      field.append(answer);
      const button=node("button","Send answer to student","action gold");button.type="button";
      button.addEventListener("click",async()=>{
        const response=answer.value.trim();
        if(response.length<2){status("teacherQuestionQueueStatus","Please write an answer before submitting.",true);return;}
        button.disabled=true;
        const {error:saveError}=await db().rpc("answer_student_question",{p_question_id:item.id,p_response:response});
        if(saveError){button.disabled=false;status("teacherQuestionQueueStatus","Answer could not be saved: "+saveError.message,true);return;}
        status("teacherQuestionQueueStatus","Answer sent. The student can now see it in their Tutor Hub.");
        await loadTeacherQueue();
      });
      card.append(field,button);box.append(card);
    });
  }

  async function loadAdminQueue(){
    const box=$("adminStudentQuestionQueue");
    if(!box || !active("admin")) return;
    const {data,error}=await db().rpc("get_teacher_question_queue");
    if(error){box.replaceChildren(node("p","Question oversight is unavailable until the workflow SQL setup is applied.","muted"));return;}
    const rows=Array.isArray(data)?data:[];
    box.replaceChildren();
    if(!rows.length){box.append(node("p","No unanswered student questions.","muted"));return;}
    rows.forEach(item=>{
      const card=node("article",undefined,"item");
      card.append(node("strong",item.subject_name+" · "+item.class_name));
      card.append(node("small","Student: "+item.student_name+" · "+item.term_name+" "+item.academic_year,"muted"));
      const q=node("p",item.question);q.style.whiteSpace="pre-wrap";card.append(q);
      box.append(card);
    });
  }

  function wire(){
    const form=$("studentQuestionForm");
    if(form && !form.dataset.wired){
      form.dataset.wired="1";
      form.addEventListener("submit",async event=>{
        event.preventDefault();
        if(!active("student")){status("studentQuestionStatus","Sign in with your active student account to submit a question.",true);return;}
        const question=$("studentQuestionText").value.trim();
        const subject=$("hubSubject")?.value||"";
        const button=form.querySelector('button[type="submit"]');
        if(question.length<3||question.length>800){status("studentQuestionStatus","Question must be between 3 and 800 characters.",true);return;}
        button.disabled=true;
        status("studentQuestionStatus","Submitting your question to the assigned subject teacher…");
        const {data,error}=await db().rpc("submit_student_question",{p_subject_name:subject,p_question:question});
        button.disabled=false;
        if(error){status("studentQuestionStatus","Could not submit: "+error.message,true);return;}
        form.reset();
        status("studentQuestionStatus","Question submitted successfully. Your teacher can now review it.");
        await loadStudentHistory();
      });
    }
    const openButton=$("openStudentQuestionForm");
    if(openButton && !openButton.dataset.wired){
      openButton.dataset.wired="1";
      openButton.type="button";
      openButton.setAttribute("aria-controls","studentQuestionForm");
      openButton.setAttribute("aria-expanded","false");
      openButton.onclick=()=>{
        const questionForm=$("studentQuestionForm");
        if(!questionForm)return;
        const willOpen=questionForm.classList.contains("hidden");
        questionForm.classList.toggle("hidden",!willOpen);
        openButton.setAttribute("aria-expanded",String(willOpen));
        openButton.textContent=willOpen?"Close question form":"Ask my subject teacher";
        if(willOpen)window.setTimeout(()=>$("studentQuestionText")?.focus(),0);
      };
    }
    const historyButton=$("refreshStudentQuestionHistory");
    if(historyButton && !historyButton.dataset.wired){historyButton.dataset.wired="1";historyButton.onclick=loadStudentHistory;}
    const teacherButton=$("refreshTeacherQuestionQueue");
    if(teacherButton && !teacherButton.dataset.wired){teacherButton.dataset.wired="1";teacherButton.onclick=loadTeacherQueue;}
    const adminButton=$("refreshAdminStudentQuestionQueue");
    if(adminButton && !adminButton.dataset.wired){adminButton.dataset.wired="1";adminButton.onclick=loadAdminQueue;}
  }

  function onSession(){
    wire();
    if(active("student"))loadStudentHistory();
    if(active("teacher"))loadTeacherQueue();
    if(active("admin"))loadAdminQueue();
  }
  window.addEventListener("school-session-ready",onSession);
  if(document.readyState==="loading")document.addEventListener("DOMContentLoaded",onSession);else onSession();
})();