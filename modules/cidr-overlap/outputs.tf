output "overlaps" {
  description = "One line for each collision; empty when there are none."
  value = flatten([
    for office in var.onprem_cidrs : [
      for ours in var.cloud_cidrs : "${office} overlaps ${ours}"
      if local.ranges[office].start < local.ranges[ours].start + local.ranges[ours].size
      && local.ranges[ours].start < local.ranges[office].start + local.ranges[office].size
    ]
  ])
}
