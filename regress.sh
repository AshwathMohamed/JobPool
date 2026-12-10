#!/usr/bin/env bash

# Here every thing is a global variable so like Iam not using the ay function return so like no problem but it is not correct approach

# this is the excution function

exec_command_func(){

  if [[ "$exec_count" -eq 1 ]]
  then
    run_time_calc start #here Iam using the start as a key word to mention it as start time 
    my_timeout "$timeout" bash -c "$command" > "logs/$i-$job_name".log 2>&1 #this will pass what command runs in the output and time out will wait upto tha time
    command_status_1=$? # here Iam using this beacuse the normal return of this func will be return always 0 because the run_time_calc end is the last command executed 
    run_time_calc end #here Iam using the end as a key word to mention it as a end time 
  else 
    run_time_calc start
    my_timeout "$timeout" bash  -c "$command" > "logs/$i-$job_name".retry.log 2>&1
    command_status_2=$?
    run_time_calc end
  fi
}

# this is the run time calculator

run_time_calc(){
  if [[ "$1" ==  "start" ]]
  then 
    start_time=$SECONDS
  else
    end_time=$SECONDS
    total_run_time=$(("$end_time"-"$start_time"))
  fi
}


# this is the function that will run the job

run_job_func(){
  exec_count=1
  exec_command_func
  printf '%s\t%d\t%d\n' "$job_name" "$exec_count" "$command_status_1" > "$results_dir/$i.result" #This print the job name and execution count and exit code in that file 
  if [[ "$command_status_1" -eq 0 ]]
  then
    echo "the $command excuted sucessfully in the first run"
    echo "the total excution time is  $total_run_time "
  else
    echo "the $command has been failed first  time "
    echo "the total excution time is  $total_run_time "
    if (( command_status_1 == 124 ))
    then
      echo "the $command timed out so it will not be retried"
    else
      ((exec_count+=1))
      exec_command_func
      printf '%s\t%d\t%d\n' "$job_name" "$exec_count" "$command_status_2" > "$results_dir/$i.result"
      if  [[ "$command_status_2" -eq 0 ]]
      then
        echo "the $command  excuted sucessfully in the second run"
        echo "the total excution time is  $total_run_time "
      else
        echo "the $command failed in the second run also"
        echo "the total excution time is  $total_run_time "
      fi
    fi
  fi
}

#Terminates a process and child process recursively 

kill_tree(){
  local pid=$1 child children 
  children=$(pgrep -P "$pid")
  kill -TERM "$pid" 2>/dev/null #kill the parent Id
  for child in $children
  do
    kill_tree "$child" #kill all the child tree recursively
  done
}

my_timeout(){
  local secs=$1 flag cmd_pid watcher_pid cmd_status
  shift
  flag="$results_dir/$i.timedout"
  rm -f "$flag"
  setsid "$@" &
  cmd_pid=$!
  (
    sleep "$secs"
    : > "$flag"
    kill -TERM -- "-$cmd_pid" 2>/dev/null
    sleep 2
    kill -KILL -- "-$cmd_pid" 2>/dev/null
  ) &
  watcher_pid=$!
  wait "$cmd_pid" 2>/dev/null
  cmd_status=$?
  kill_tree "$watcher_pid"
  wait "$watcher_pid" 2>/dev/null
  if [[ -e "$flag" ]]
  then
    return 124
  fi
  return "$cmd_status"
}

#The clean up function

cleanup(){
  trap - INT TERM
  echo "Itnerupt have occured">&2
  local pid
  for pid in $(jobs -p) #this gets all the pid and loop over it
  do
    kill_tree "$pid"
  done
  wait 2>/dev/null
}

# this is the main code  

if [[ $# -ne 1 || ! -f $1 ]]
then
  echo "usage: $0 jobs.tsv" >&2
  exit 2
fi
echo "the name of the file is $1"
mapfile -t  linesinfile < <(grep -v -e '^#' -e '^$' "$1") #mapfile take each line as in the file as one value
max_len_linesinfile=${#linesinfile[@]}
results_dir=$(mktemp -d) || exit 1 #This  create a temp directory and return the path 
trap 'cleanup;exit 130' INT TERM #This call's the cleanup func when ctrl+c pressed
trap 'rm -rf "$results_dir"' EXIT #This help's to delete temp result dir when script ended prematurely
mkdir -p logs || exit 1
for ((i=0;i<max_len_linesinfile;i++))
do
  IFS=$'\t' read -r  job_name command timeout <<< "${linesinfile[$i]}" #this  take each line as string and store each value in the three variables
  echo "$job_name-$command-$timeout"
  job_count=$(jobs -r|wc -l)
  while (("$job_count" >= 2)) # This loop help's to check and wait for  job count  if it greater then 2 wait
  do
    wait -n
    job_count=$(jobs -r|wc -l) # This help to update job count
  done
  run_job_func & # this make all the jobs to run parallel
done
wait  #this tell wait untill all the background function are completed
j=0
pass_count=0
fail_count=0
declare -A sig_count sig_jobs
while (( j < max_len_linesinfile ))
do
  if [[ -s "$results_dir/$j.result" ]]
  then
    IFS=$'\t' read -r name attempts status < "$results_dir/$j.result"
  else
    name="?"; attempts=0; status=255      # job never reported, count as failed
  fi
  if (( status == 0 )); then
    (( pass_count += 1 ))
    printf 'pass\t%s\t(attempts %s)\n' "$name" "$attempts" >> "$results_dir/final_summary.txt"
  else
    (( fail_count += 1 ))
    printf 'fail\t%s\t(exit %s)\n' "$name" "$status" >> "$results_dir/final_summary.txt"
    if [[ "$attempts" -eq 2 ]]
    then
      logfile="logs/$j-$name.retry.log"
    else
      logfile="logs/$j-$name.log"
    fi
    tail -n 5 "$logfile" 2>/dev/null >> "$results_dir/final_summary.txt"
    if (( status == 124 ))
    then
      sig="timed out"
    else
      sig=$(grep -v '^$' "$logfile" 2>/dev/null | tail -n 1)
      if [[ -z "$sig" ]]
      then
        sig="exit $status, no output"
      else
        sig=$(sed -E 's/[0-9]+/N/g' <<< "$sig")
      fi
    fi
    sig_count["$sig"]=$(( ${sig_count["$sig"]:-0} + 1 ))
    sig_jobs["$sig"]+="$name "
  fi
  (( j += 1 ))
done
if (( fail_count > 0 ))
then
  echo "failure groups:" >> "$results_dir/final_summary.txt"
  for sig in "${!sig_count[@]}"
  do
    printf '%d job(s): %s\n    %s\n' "${sig_count["$sig"]}" "$sig" "${sig_jobs["$sig"]}" >> "$results_dir/final_summary.txt"
  done
fi
printf 'pass %d\tfail %d\n' "$pass_count" "$fail_count" >> "$results_dir/final_summary.txt"
cat "$results_dir/final_summary.txt"   # show the summary on screen
(( fail_count == 0 ))
